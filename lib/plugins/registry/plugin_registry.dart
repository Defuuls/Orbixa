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

  List<Plugin> get allPluginMetadata => [
        ..._adapters.values.map(
          (a) => Plugin(
            id: a.metadata.id,
            name: a.metadata.name,
            version: a.metadata.version,
            description: a.metadata.description,
            softwareType: a.metadata.softwareType,
            supportedDomains: a.metadata.supportedDomains,
            capabilities: a.metadata.capabilities,
            isBuiltIn: a.metadata.isBuiltIn,
            isEnabled: isEnabled(a.metadata.id),
          ),
        ),
        ..._archiveAdapters.values.map(
          (a) => Plugin(
            id: a.metadata.id,
            name: a.metadata.name,
            version: a.metadata.version,
            description: a.metadata.description,
            softwareType: a.metadata.softwareType,
            supportedDomains: a.metadata.supportedDomains,
            capabilities: a.metadata.capabilities,
            isBuiltIn: a.metadata.isBuiltIn,
            isEnabled: isEnabled(a.metadata.id),
          ),
        ),
      ];
}
