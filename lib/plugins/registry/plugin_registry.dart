import 'package:imageboard_models/imageboard_models.dart';
import 'package:imageboard_plugin_api/imageboard_plugin_api.dart';

/// Central registry for built-in and configuration-based imageboard & archive plugins.
class PluginRegistry {
  final Map<String, ImageboardAdapter> _adapters =
      <String, ImageboardAdapter>{};
  final Map<String, ArchiveAdapter> _archiveAdapters =
      <String, ArchiveAdapter>{};
  final Map<String, bool> _enabledState = <String, bool>{};

  void registerAdapter(ImageboardAdapter adapter) {
    final id = adapter.metadata.id;
    _adapters[id] = adapter;
    _enabledState.putIfAbsent(id, () => adapter.metadata.isEnabled);
  }

  void registerArchiveAdapter(ArchiveAdapter adapter) {
    final id = adapter.metadata.id;
    _archiveAdapters[id] = adapter;
    _enabledState.putIfAbsent(id, () => adapter.metadata.isEnabled);
  }

  void setEnabled(String pluginId, bool enabled) {
    _enabledState[pluginId] = enabled;
  }

  bool isEnabled(String pluginId) => _enabledState[pluginId] ?? true;

  ImageboardAdapter? getAdapter(String pluginId) {
    if (!isEnabled(pluginId)) return null;
    return _adapters[pluginId];
  }

  ArchiveAdapter? getArchiveAdapter(String pluginId) {
    if (!isEnabled(pluginId)) return null;
    return _archiveAdapters[pluginId];
  }

  List<ImageboardAdapter> get allAdapters =>
      _adapters.values.where((a) => isEnabled(a.metadata.id)).toList();

  List<ArchiveAdapter> get allArchiveAdapters =>
      _archiveAdapters.values.where((a) => isEnabled(a.metadata.id)).toList();

  Plugin _withEnabledState(Plugin meta) => Plugin(
    id: meta.id,
    name: meta.name,
    version: meta.version,
    description: meta.description,
    softwareType: meta.softwareType,
    supportedDomains: meta.supportedDomains,
    capabilities: meta.capabilities,
    isBuiltIn: meta.isBuiltIn,
    isEnabled: isEnabled(meta.id),
  );

  List<Plugin> get allPluginMetadata => [
    ..._adapters.values.map((a) => _withEnabledState(a.metadata)),
    ..._archiveAdapters.values.map((a) => _withEnabledState(a.metadata)),
  ];
}
