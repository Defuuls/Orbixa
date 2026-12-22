#ifndef ORBIXA_PLATFORM_CHANNEL_H_
#define ORBIXA_PLATFORM_CHANNEL_H_

#include <flutter_linux/flutter_linux.h>
#include <gtk/gtk.h>

G_BEGIN_DECLS

// Native folder picker, vault text save/import, designated-folder copies,
// and external URLs. The returned channel is owned by the caller.
FlMethodChannel* orbixa_platform_channel_new(FlView* view, GtkWindow* window);

G_END_DECLS

#endif  // ORBIXA_PLATFORM_CHANNEL_H_
