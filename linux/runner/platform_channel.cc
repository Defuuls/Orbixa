#include "platform_channel.h"

#include <string.h>

namespace {

const char kVersionFile[] = "/usr/share/orbixa/version";

void respond(FlMethodCall* call, FlValue* result) {
  g_autoptr(FlMethodResponse) response =
      FL_METHOD_RESPONSE(fl_method_success_response_new(result));
  g_autoptr(GError) error = nullptr;
  if (!fl_method_call_respond(call, response, &error)) {
    g_warning("Orbixa platform channel: %s", error->message);
  }
}

void respond_bool(FlMethodCall* call, gboolean value) {
  g_autoptr(FlValue) result = fl_value_new_bool(value);
  respond(call, result);
}

const gchar* string_arg(FlValue* args, const gchar* key) {
  if (args == nullptr || fl_value_get_type(args) != FL_VALUE_TYPE_MAP) {
    return nullptr;
  }
  FlValue* value = fl_value_lookup_string(args, key);
  if (value == nullptr || fl_value_get_type(value) != FL_VALUE_TYPE_STRING) {
    return nullptr;
  }
  return fl_value_get_string(value);
}

gchar* unique_destination(const gchar* directory, const gchar* filename) {
  g_autofree gchar* first = g_build_filename(directory, filename, nullptr);
  if (!g_file_test(first, G_FILE_TEST_EXISTS)) {
    return g_steal_pointer(&first);
  }

  const gchar* dot = strrchr(filename, '.');
  gsize stem_len = dot == nullptr ? strlen(filename) : (gsize)(dot - filename);
  const gchar* ext = dot == nullptr ? "" : dot;
  for (int index = 2; index < 1000; index++) {
    g_autofree gchar* next_name =
        g_strdup_printf("%.*s-%d%s", (int)stem_len, filename, index, ext);
    g_autofree gchar* candidate =
        g_build_filename(directory, next_name, nullptr);
    if (!g_file_test(candidate, G_FILE_TEST_EXISTS)) {
      return g_steal_pointer(&candidate);
    }
  }
  return g_steal_pointer(&first);
}

gboolean copy_into_directory(const gchar* source,
                             const gchar* directory,
                             const gchar* filename,
                             GError** error) {
  if (source == nullptr || directory == nullptr || filename == nullptr) {
    return FALSE;
  }
  if (!g_file_test(source, G_FILE_TEST_IS_REGULAR) ||
      !g_file_test(directory, G_FILE_TEST_IS_DIR)) {
    return FALSE;
  }
  g_autofree gchar* safe_name = g_path_get_basename(filename);
  if (safe_name == nullptr || safe_name[0] == '\0' ||
      strcmp(safe_name, ".") == 0 || strcmp(safe_name, "..") == 0 ||
      strchr(safe_name, '/') != nullptr) {
    return FALSE;
  }

  g_autofree gchar* target = unique_destination(directory, safe_name);
  g_autoptr(GFile) from = g_file_new_for_path(source);
  g_autoptr(GFile) to = g_file_new_for_path(target);
  return g_file_copy(from, to, G_FILE_COPY_NONE, nullptr, nullptr, nullptr,
                     error);
}

gchar* downloads_directory() {
  const gchar* special = g_get_user_special_dir(G_USER_DIRECTORY_DOWNLOAD);
  gchar* path = special != nullptr
                    ? g_strdup(special)
                    : g_build_filename(g_get_home_dir(), "Downloads", nullptr);
  if (g_mkdir_with_parents(path, 0755) != 0) {
    g_free(path);
    return nullptr;
  }
  return path;
}

void pick_download_location(FlMethodCall* call, GtkWindow* window) {
  GtkWidget* dialog = gtk_file_chooser_dialog_new(
      "Choose download folder", window, GTK_FILE_CHOOSER_ACTION_SELECT_FOLDER,
      "_Cancel", GTK_RESPONSE_CANCEL, "_Select", GTK_RESPONSE_ACCEPT, nullptr);
  gtk_file_chooser_set_local_only(GTK_FILE_CHOOSER(dialog), TRUE);
  gchar* path = nullptr;
  if (gtk_dialog_run(GTK_DIALOG(dialog)) == GTK_RESPONSE_ACCEPT) {
    path = gtk_file_chooser_get_filename(GTK_FILE_CHOOSER(dialog));
  }
  gtk_widget_destroy(dialog);

  if (path == nullptr || path[0] == '\0') {
    g_free(path);
    g_autoptr(FlValue) result = fl_value_new_null();
    respond(call, result);
    return;
  }

  g_autofree gchar* label = g_path_get_basename(path);
  g_autoptr(FlValue) result = fl_value_new_map();
  fl_value_set_string_take(result, "uri", fl_value_new_string(path));
  fl_value_set_string_take(result, "label", fl_value_new_string(label));
  g_free(path);
  respond(call, result);
}

void export_text_file(FlMethodCall* call, GtkWindow* window) {
  FlValue* args = fl_method_call_get_args(call);
  const gchar* filename = string_arg(args, "filename");
  const gchar* contents = string_arg(args, "contents");
  if (filename == nullptr || contents == nullptr || filename[0] == '\0') {
    g_autoptr(FlValue) result = fl_value_new_string("failed");
    respond(call, result);
    return;
  }
  g_autofree gchar* safe_name = g_path_get_basename(filename);
  if (safe_name == nullptr || safe_name[0] == '\0' ||
      strcmp(safe_name, ".") == 0 || strcmp(safe_name, "..") == 0) {
    g_autoptr(FlValue) result = fl_value_new_string("failed");
    respond(call, result);
    return;
  }

  GtkWidget* dialog = gtk_file_chooser_dialog_new(
      "Save Portable Vault", window, GTK_FILE_CHOOSER_ACTION_SAVE, "_Cancel",
      GTK_RESPONSE_CANCEL, "_Save", GTK_RESPONSE_ACCEPT, nullptr);
  gtk_file_chooser_set_local_only(GTK_FILE_CHOOSER(dialog), TRUE);
  gtk_file_chooser_set_do_overwrite_confirmation(GTK_FILE_CHOOSER(dialog),
                                                 TRUE);
  gtk_file_chooser_set_current_name(GTK_FILE_CHOOSER(dialog), safe_name);

  GtkFileFilter* json_filter = gtk_file_filter_new();
  gtk_file_filter_set_name(json_filter, "JSON files");
  gtk_file_filter_add_pattern(json_filter, "*.json");
  gtk_file_chooser_add_filter(GTK_FILE_CHOOSER(dialog), json_filter);
  GtkFileFilter* all_filter = gtk_file_filter_new();
  gtk_file_filter_set_name(all_filter, "All files");
  gtk_file_filter_add_pattern(all_filter, "*");
  gtk_file_chooser_add_filter(GTK_FILE_CHOOSER(dialog), all_filter);

  gchar* path = nullptr;
  if (gtk_dialog_run(GTK_DIALOG(dialog)) == GTK_RESPONSE_ACCEPT) {
    path = gtk_file_chooser_get_filename(GTK_FILE_CHOOSER(dialog));
  }
  gtk_widget_destroy(dialog);

  if (path == nullptr || path[0] == '\0') {
    g_free(path);
    g_autoptr(FlValue) result = fl_value_new_string("cancelled");
    respond(call, result);
    return;
  }

  g_autoptr(GError) error = nullptr;
  gboolean wrote =
      g_file_set_contents(path, contents, (gssize)strlen(contents), &error);
  g_free(path);
  if (!wrote) {
    if (error != nullptr) {
      g_warning("Orbixa vault export: %s", error->message);
    }
    g_autoptr(FlValue) result = fl_value_new_string("failed");
    respond(call, result);
    return;
  }
  g_autoptr(FlValue) result = fl_value_new_string("saved");
  respond(call, result);
}

void import_text_file(FlMethodCall* call, GtkWindow* window) {
  GtkWidget* dialog = gtk_file_chooser_dialog_new(
      "Import Portable Vault", window, GTK_FILE_CHOOSER_ACTION_OPEN, "_Cancel",
      GTK_RESPONSE_CANCEL, "_Open", GTK_RESPONSE_ACCEPT, nullptr);
  gtk_file_chooser_set_local_only(GTK_FILE_CHOOSER(dialog), TRUE);

  GtkFileFilter* json_filter = gtk_file_filter_new();
  gtk_file_filter_set_name(json_filter, "JSON files");
  gtk_file_filter_add_pattern(json_filter, "*.json");
  gtk_file_chooser_add_filter(GTK_FILE_CHOOSER(dialog), json_filter);
  GtkFileFilter* all_filter = gtk_file_filter_new();
  gtk_file_filter_set_name(all_filter, "All files");
  gtk_file_filter_add_pattern(all_filter, "*");
  gtk_file_chooser_add_filter(GTK_FILE_CHOOSER(dialog), all_filter);

  gchar* path = nullptr;
  if (gtk_dialog_run(GTK_DIALOG(dialog)) == GTK_RESPONSE_ACCEPT) {
    path = gtk_file_chooser_get_filename(GTK_FILE_CHOOSER(dialog));
  }
  gtk_widget_destroy(dialog);

  if (path == nullptr || path[0] == '\0') {
    g_free(path);
    g_autoptr(FlValue) result = fl_value_new_null();
    respond(call, result);
    return;
  }

  gchar* contents = nullptr;
  gsize length = 0;
  g_autoptr(GError) error = nullptr;
  gboolean read = g_file_get_contents(path, &contents, &length, &error);
  g_free(path);
  if (!read || contents == nullptr) {
    g_free(contents);
    if (error != nullptr) {
      g_warning("Orbixa vault import: %s", error->message);
    }
    g_autoptr(FlValue) result = fl_value_new_null();
    respond(call, result);
    return;
  }
  g_autoptr(FlValue) result = fl_value_new_string(contents);
  g_free(contents);
  respond(call, result);
}

void save_to_custom_location(FlMethodCall* call) {
  FlValue* args = fl_method_call_get_args(call);
  const gchar* source = string_arg(args, "localPath");
  const gchar* filename = string_arg(args, "filename");
  const gchar* destination = string_arg(args, "destinationUri");
  if (destination != nullptr && g_str_has_prefix(destination, "content://")) {
    respond_bool(call, FALSE);
    return;
  }
  g_autoptr(GError) error = nullptr;
  gboolean copied =
      copy_into_directory(source, destination, filename, &error);
  if (error != nullptr) {
    g_warning("Orbixa save to folder: %s", error->message);
  }
  respond_bool(call, copied);
}

void export_to_downloads(FlMethodCall* call) {
  const gchar* source =
      string_arg(fl_method_call_get_args(call), "localPath");
  g_autofree gchar* directory = downloads_directory();
  g_autofree gchar* filename =
      source == nullptr ? nullptr : g_path_get_basename(source);
  g_autoptr(GError) error = nullptr;
  gboolean copied =
      copy_into_directory(source, directory, filename, &error);
  if (error != nullptr) {
    g_warning("Orbixa download folder: %s", error->message);
  }
  respond_bool(call, copied);
}

void open_external_url(FlMethodCall* call, GtkWindow* window) {
  const gchar* url = string_arg(fl_method_call_get_args(call), "url");
  if (url == nullptr ||
      !(g_str_has_prefix(url, "https://") || g_str_has_prefix(url, "http://"))) {
    respond_bool(call, FALSE);
    return;
  }
  g_autoptr(GError) error = nullptr;
  gboolean opened =
      gtk_show_uri_on_window(window, url, GDK_CURRENT_TIME, &error);
  if (error != nullptr) {
    g_warning("Orbixa open URL: %s", error->message);
  }
  respond_bool(call, opened);
}

void get_app_version(FlMethodCall* call) {
  g_autofree gchar* contents = nullptr;
  if (!g_file_get_contents(kVersionFile, &contents, nullptr, nullptr)) {
    g_autoptr(FlValue) result = fl_value_new_null();
    respond(call, result);
    return;
  }
  g_strstrip(contents);
  if (contents[0] == '\0') {
    g_autoptr(FlValue) result = fl_value_new_null();
    respond(call, result);
    return;
  }
  g_autoptr(FlValue) result = fl_value_new_string(contents);
  respond(call, result);
}

void method_call_cb(FlMethodChannel* channel,
                    FlMethodCall* method_call,
                    gpointer user_data) {
  GtkWindow* window = GTK_WINDOW(user_data);
  const gchar* method = fl_method_call_get_name(method_call);
  if (strcmp(method, "pickDownloadLocation") == 0) {
    pick_download_location(method_call, window);
  } else if (strcmp(method, "exportTextFile") == 0) {
    export_text_file(method_call, window);
  } else if (strcmp(method, "importTextFile") == 0) {
    import_text_file(method_call, window);
  } else if (strcmp(method, "saveToCustomLocation") == 0) {
    save_to_custom_location(method_call);
  } else if (strcmp(method, "exportToGallery") == 0) {
    export_to_downloads(method_call);
  } else if (strcmp(method, "openExternalUrl") == 0) {
    open_external_url(method_call, window);
  } else if (strcmp(method, "getAppVersion") == 0) {
    get_app_version(method_call);
  } else {
    fl_method_call_respond_not_implemented(method_call, nullptr);
  }
}

}  // namespace

FlMethodChannel* orbixa_platform_channel_new(FlView* view, GtkWindow* window) {
  FlEngine* engine = fl_view_get_engine(view);
  FlBinaryMessenger* messenger = fl_engine_get_binary_messenger(engine);
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  FlMethodChannel* channel = fl_method_channel_new(
      messenger, "com.orbixa/platform", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(channel, method_call_cb,
                                            g_object_ref(window), g_object_unref);
  return channel;
}
