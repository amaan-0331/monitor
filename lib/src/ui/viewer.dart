import 'package:flutter/material.dart';

import 'package:monitor/monitor.dart';
import 'package:monitor/src/models/api_log_entry.dart';
import 'package:monitor/src/ui/log_details/details_sheet.dart';
import 'package:monitor/src/ui/settings/settings_page.dart';
import 'package:monitor/src/ui/table_viewer.dart';
import 'package:monitor/src/ui/theme.dart';

/// Global function to open Monitor viewer from anywhere in the app.
/// Requires [Monitor.navigatorKey] to be set in the app's MaterialApp.
void showMonitor() {
  final navigator = Monitor.navigatorKey?.currentState;
  if (navigator != null) {
    navigator.push(
      MaterialPageRoute<void>(builder: (context) => const MonitorView()),
    );
  } else {
    debugPrint(
      'Monitor.navigatorKey is not set. '
      'Set it in your MaterialApp to use showMonitor().',
    );
  }
}

/// The main view displaying the list of intercepted network traffic.
class MonitorView extends StatelessWidget {
  const MonitorView({super.key});

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: MonitorTheme.data,
      child: Navigator(
        onGenerateRoute: (settings) {
          return MaterialPageRoute(
            settings: settings,
            builder: (context) => const MonitorDashboard(),
          );
        },
      ),
    );
  }
}

class MonitorDashboard extends StatefulWidget {
  const MonitorDashboard({super.key});

  @override
  State<MonitorDashboard> createState() => _MonitorDashboardState();
}

class _MonitorDashboardState extends State<MonitorDashboard> {
  int _currentIndex = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: CustomColors.surface,
      appBar: AppBar(
        title: const Text(
          'Monitor',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color: CustomColors.onSurface,
          ),
        ),
        centerTitle: true,
        leading: BackButton(
          onPressed: () => Navigator.of(context, rootNavigator: true).pop(),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.delete_sweep_outlined),
            tooltip: 'Clear logs',
            onPressed: () {
              Monitor.instance.clearLogs();
              setState(() {});
            },
          ),
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            tooltip: 'Settings',
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (context) => const MonitorSettingsPage(),
                ),
              );
            },
          ),
        ],
      ),
      body: IndexedStack(
        index: _currentIndex,
        children: const [_ListView(), TableLogViewer()],
      ),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _currentIndex,
        onTap: (index) {
          setState(() {
            _currentIndex = index;
          });
        },
        items: const [
          BottomNavigationBarItem(icon: Icon(Icons.list), label: 'List'),
          BottomNavigationBarItem(
            icon: Icon(Icons.table_chart),
            label: 'Table',
          ),
        ],
      ),
    );
  }
}

class _ListView extends StatefulWidget {
  const _ListView();

  @override
  State<_ListView> createState() => _ListViewState();
}

class _ListViewState extends State<_ListView> {
  /// Above this width the list and the details share the screen side by side
  /// instead of the details opening as a bottom sheet.
  static const double _splitLayoutBreakpoint = 900;

  final _searchController = TextEditingController();
  final _scrollController = ScrollController();

  final Set<HttpLogState> _selectedStates = {};
  final Set<String> _selectedMethods = {};
  bool _showHttpLogs = true;
  bool _showMessageLogs = true;
  String _searchQuery = '';

  /// Selected entry in the split layout. Stored by id so the details pane keeps
  /// following the entry as it is updated in place (pending -> completed).
  String? _selectedLogId;

  @override
  void dispose() {
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  List<LogEntry> _filterLogs(List<LogEntry> logs) {
    var filtered = logs;

    if (_searchQuery.isNotEmpty) {
      filtered = Monitor.instance.search(_searchQuery);
    }

    // Filter by entry type
    filtered = filtered.where((log) {
      return switch (log) {
        HttpLogEntry() => _showHttpLogs,
        MessageLogEntry() => _showMessageLogs,
      };
    }).toList();

    // Filter HTTP logs by state
    if (_selectedStates.isNotEmpty) {
      filtered = filtered.where((log) {
        return switch (log) {
          final HttpLogEntry entry => _selectedStates.contains(entry.state),
          MessageLogEntry() => true, // Don't filter messages by HTTP state
        };
      }).toList();
    }

    // Filter by HTTP method
    if (_selectedMethods.isNotEmpty) {
      filtered = filtered.where((log) {
        return switch (log) {
          final HttpLogEntry entry => _selectedMethods.contains(entry.method),
          MessageLogEntry() => true, // Don't filter messages by method
        };
      }).toList();
    }

    return filtered;
  }

  LogEntry? _findLog(List<LogEntry> logs, String? id) {
    if (id == null) return null;
    for (final log in logs) {
      if (log.id == id) return log;
    }
    return null;
  }

  void _openLog(LogEntry log, {required bool isSplit}) {
    if (isSplit) {
      setState(() => _selectedLogId = log.id);
    } else {
      showLogDetails(context, log: log);
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<LogEntry>>(
      stream: Monitor.instance.logStream,
      initialData: Monitor.instance.logs,
      builder: (context, snapshot) {
        final allLogs = snapshot.data ?? [];
        final logs = _filterLogs(allLogs);

        return LayoutBuilder(
          builder: (context, constraints) {
            final isSplit = constraints.maxWidth >= _splitLayoutBreakpoint;
            final list = _buildList(
              logs: logs,
              isAbsoluteEmpty: allLogs.isEmpty,
              isSplit: isSplit,
            );

            if (!isSplit) return list;

            // Selection is resolved against the unfiltered list so the details
            // stay open while the filters change.
            final selected = _findLog(allLogs, _selectedLogId);

            return Row(
              children: [
                Expanded(child: list),
                const VerticalDivider(width: 1, color: CustomColors.divider),
                Expanded(
                  child: selected == null
                      ? const _NoSelectionState()
                      : LogDetailsPanel(
                          key: ValueKey(selected.id),
                          log: selected,
                          onClose: () => setState(() => _selectedLogId = null),
                        ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildList({
    required List<LogEntry> logs,
    required bool isAbsoluteEmpty,
    required bool isSplit,
  }) {
    return Column(
      children: [
        _buildSearchBar(),
        _buildFilterBar(),
        const Divider(height: 1),
        Expanded(
          child: logs.isEmpty
              ? _buildEmptyState(isAbsoluteEmpty)
              : ListView.builder(
                  controller: _scrollController,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  itemCount: logs.length,
                  itemBuilder: (context, index) {
                    final log = logs[index];
                    return _LogEntryCard(
                      log: log,
                      selected: isSplit && log.id == _selectedLogId,
                      onTap: () => _openLog(log, isSplit: isSplit),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildSearchBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: TextField(
        controller: _searchController,
        style: const TextStyle(color: CustomColors.onSurface),
        decoration: InputDecoration(
          hintText: 'URL, method, or message...',
          hintStyle: const TextStyle(color: CustomColors.onSurfaceVariant),
          prefixIcon: const Icon(Icons.search, size: 20),
          suffixIcon: _searchQuery.isNotEmpty
              ? IconButton(
                  icon: const Icon(Icons.clear, size: 20),
                  onPressed: () {
                    _searchController.clear();
                    setState(() => _searchQuery = '');
                  },
                )
              : null,
          filled: true,
          fillColor: CustomColors.surfaceContainerHigh,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide.none,
          ),
          contentPadding: const EdgeInsets.symmetric(vertical: 8),
        ),
        onChanged: (value) => setState(() => _searchQuery = value),
      ),
    );
  }

  Widget _buildFilterBar() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          // Entry type filters
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: _buildFilterChip(
              label: 'HTTP',
              selected: _showHttpLogs,
              onSelected: (selected) {
                setState(() => _showHttpLogs = selected);
              },
              color: CustomColors.primary,
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: _buildFilterChip(
              label: 'Messages',
              selected: _showMessageLogs,
              onSelected: (selected) {
                setState(() => _showMessageLogs = selected);
              },
              color: CustomColors.tertiary,
            ),
          ),
          const SizedBox(width: 8),
          // HTTP state filters
          ...HttpLogState.values.map(
            (state) => Padding(
              padding: const EdgeInsets.only(right: 8),
              child: _buildFilterChip(
                label: state.label,
                selected: _selectedStates.contains(state),
                onSelected: (selected) {
                  setState(
                    () => selected
                        ? _selectedStates.add(state)
                        : _selectedStates.remove(state),
                  );
                },
                color: state.color,
              ),
            ),
          ),
          const SizedBox(width: 8),
          // HTTP method filters
          ...['GET', 'POST', 'PUT', 'DELETE'].map(
            (method) => Padding(
              padding: const EdgeInsets.only(right: 8),
              child: _buildFilterChip(
                label: method,
                selected: _selectedMethods.contains(method),
                onSelected: (selected) {
                  setState(
                    () => selected
                        ? _selectedMethods.add(method)
                        : _selectedMethods.remove(method),
                  );
                },
                color: CustomColors.secondary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterChip({
    required String label,
    required bool selected,
    required ValueChanged<bool> onSelected,
    required Color color,
  }) {
    return FilterChip(
      label: Text(label, style: const TextStyle(fontSize: 11)),
      selected: selected,
      onSelected: onSelected,
      selectedColor: color,
      checkmarkColor: Colors.black,
      backgroundColor: CustomColors.surfaceContainerHigh,
      labelStyle: TextStyle(
        color: selected ? Colors.black : CustomColors.onSurfaceVariant,
        fontWeight: selected ? FontWeight.bold : FontWeight.normal,
      ),
      visualDensity: VisualDensity.compact,
    );
  }

  Widget _buildEmptyState(bool isAbsoluteEmpty) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.blind, size: 48, color: CustomColors.outline),
          const SizedBox(height: 16),
          Text(
            isAbsoluteEmpty ? 'No logs captured yet' : 'No logs match filters',
            style: const TextStyle(color: CustomColors.outline),
          ),
        ],
      ),
    );
  }
}

class _LogEntryCard extends StatelessWidget {
  const _LogEntryCard({
    required this.log,
    required this.selected,
    required this.onTap,
  });
  final LogEntry log;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return switch (log) {
      final HttpLogEntry entry => _HttpLogCard(
        entry: entry,
        selected: selected,
        onTap: onTap,
      ),
      final MessageLogEntry entry => _MessageLogCard(
        entry: entry,
        selected: selected,
        onTap: onTap,
      ),
    };
  }
}

class _HttpLogCard extends StatelessWidget {
  const _HttpLogCard({
    required this.entry,
    required this.selected,
    required this.onTap,
  });
  final HttpLogEntry entry;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      color: selected ? CustomColors.surfaceContainerHigh : null,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: selected
              ? CustomColors.primary
              : entry.isError
              ? CustomColors.error.withValues(alpha: .3)
              : entry.isPending
              ? CustomColors.warning.withValues(alpha: .3)
              : CustomColors.outlineVariant,
          width: selected ? 1.5 : 1,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  // State badge
                  _Badge(label: entry.state.label, color: entry.state.color),
                  const SizedBox(width: 6),
                  // Method badge
                  _Badge(label: entry.method, color: CustomColors.tertiary),
                  const Spacer(),
                  // Pending indicator
                  if (entry.isPending) ...[
                    const SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Text(
                    entry.timeText,
                    style: const TextStyle(
                      fontSize: 10,
                      fontFamily: 'monospace',
                      color: CustomColors.outline,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                entry.url,
                style: const TextStyle(
                  fontSize: 13,
                  fontFamily: 'monospace',
                  color: CustomColors.onSurface,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              if (entry.isCompleted) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    if (entry.statusCode != null)
                      _StatusIndicator(
                        code: entry.statusCode!,
                        color: entry.isError
                            ? CustomColors.error
                            : CustomColors.success,
                      ),
                    if (entry.statusCode != null) const SizedBox(width: 12),
                    if (entry.duration != null)
                      _InfoTag(
                        icon: Icons.timer_outlined,
                        label: entry.durationText,
                      ),
                    if (entry.duration != null) const SizedBox(width: 12),
                    if (entry.responseSize != null)
                      _InfoTag(
                        icon: Icons.data_usage,
                        label: entry.responseSizeText,
                      ),
                  ],
                ),
              ],
              if (entry.errorMessage != null) ...[
                const SizedBox(height: 8),
                Text(
                  entry.errorMessage!,
                  style: const TextStyle(
                    color: CustomColors.error,
                    fontSize: 12,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _MessageLogCard extends StatelessWidget {
  const _MessageLogCard({
    required this.entry,
    required this.selected,
    required this.onTap,
  });
  final MessageLogEntry entry;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      color: selected ? CustomColors.surfaceContainerHigh : null,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: selected
              ? CustomColors.primary
              : entry.isError
              ? CustomColors.error.withValues(alpha: .3)
              : CustomColors.outlineVariant,
          width: selected ? 1.5 : 1,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  _Badge(label: entry.level.label, color: entry.level.color),
                  const Spacer(),
                  Text(
                    entry.timeText,
                    style: const TextStyle(
                      fontSize: 10,
                      fontFamily: 'monospace',
                      color: CustomColors.outline,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                entry.message,
                style: const TextStyle(
                  fontSize: 13,
                  fontFamily: 'monospace',
                  color: CustomColors.onSurface,
                ),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
              if (entry.url != null) ...[
                const SizedBox(height: 8),
                Text(
                  entry.url!,
                  style: const TextStyle(
                    fontSize: 11,
                    fontFamily: 'monospace',
                    color: CustomColors.outline,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Placeholder shown in the details pane of the split layout when nothing is
/// selected.
class _NoSelectionState extends StatelessWidget {
  const _NoSelectionState();

  @override
  Widget build(BuildContext context) {
    return const ColoredBox(
      color: CustomColors.surface,
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.ads_click_outlined,
              size: 40,
              color: CustomColors.outline,
            ),
            SizedBox(height: 12),
            Text(
              'Select a log to see details',
              style: TextStyle(color: CustomColors.outline),
            ),
          ],
        ),
      ),
    );
  }
}

/// Helper Widgets for the Card
class _Badge extends StatelessWidget {
  const _Badge({required this.label, required this.color});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withAlpha(40),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 10,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}

class _StatusIndicator extends StatelessWidget {
  const _StatusIndicator({required this.code, required this.color});
  final int code;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(
          code >= 400 ? Icons.error : Icons.check_circle,
          size: 14,
          color: color,
        ),
        const SizedBox(width: 4),
        Text(
          '$code',
          style: TextStyle(
            color: color,
            fontSize: 12,
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
    );
  }
}

class _InfoTag extends StatelessWidget {
  const _InfoTag({required this.icon, required this.label});
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 12, color: CustomColors.outline),
        const SizedBox(width: 4),
        Text(
          label,
          style: const TextStyle(color: CustomColors.outline, fontSize: 11),
        ),
      ],
    );
  }
}
