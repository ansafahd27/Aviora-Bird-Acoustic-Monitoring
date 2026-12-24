import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../models/duty_cycle.dart';
import '../../providers/duty_cycle_provider.dart';

class DutyCycleScreen extends StatefulWidget {
  const DutyCycleScreen({
    super.key,
    required this.aruId,
    this.embedded = false,
    this.readOnly = false,
  });

  final String aruId;
  final bool embedded;
  final bool readOnly;

  @override
  State<DutyCycleScreen> createState() => _DutyCycleScreenState();
}

class _DutyCycleScreenState extends State<DutyCycleScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        context.read<DutyCycleProvider>().loadConfiguration(widget.aruId);
      }
    });
  }

  void _showAddEditDialog([DutyCycle? cycle]) {
    final isEditing = cycle != null;
    final labelController = TextEditingController(
      text:
          cycle?.label ??
          'Duty Cycle 0${context.read<DutyCycleProvider>().draftCycles.length + 1}',
    );

    int startMinutes = cycle?.startMinutes ?? (8 * 60);
    int endMinutes = cycle?.endMinutes ?? (11 * 60);
    Set<int> days = Set<int>.from(cycle?.days ?? DutyCycle.allWeekdays);

    showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            String formatMinutes(int m) {
              final h = m ~/ 60;
              final min = m % 60;
              final period = h >= 12 ? 'PM' : 'AM';
              final displayH = h == 0 ? 12 : (h > 12 ? h - 12 : h);
              return '${displayH.toString().padLeft(2, '0')}:${min.toString().padLeft(2, '0')} $period';
            }

            return AlertDialog(
              title: Text(
                isEditing ? 'Edit Operating Schedule' : 'Add Duty Cycle',
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: labelController,
                      decoration: const InputDecoration(
                        labelText: 'Cycle Label',
                        hintText: 'e.g. Predawn Survey',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            onTap: () async {
                              final picked = await showTimePicker(
                                context: context,
                                initialTime: TimeOfDay(
                                  hour: startMinutes ~/ 60,
                                  minute: startMinutes % 60,
                                ),
                              );
                              if (picked != null) {
                                setDialogState(() {
                                  startMinutes =
                                      picked.hour * 60 + picked.minute;
                                });
                              }
                            },
                            child: InputDecorator(
                              decoration: const InputDecoration(
                                labelText: 'Start Time',
                                border: OutlineInputBorder(),
                              ),
                              child: Text(formatMinutes(startMinutes)),
                            ),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: InkWell(
                            onTap: () async {
                              final picked = await showTimePicker(
                                context: context,
                                initialTime: TimeOfDay(
                                  hour: endMinutes ~/ 60,
                                  minute: endMinutes % 60,
                                ),
                              );
                              if (picked != null) {
                                setDialogState(() {
                                  endMinutes = picked.hour * 60 + picked.minute;
                                });
                              }
                            },
                            child: InputDecorator(
                              decoration: const InputDecoration(
                                labelText: 'End Time',
                                border: OutlineInputBorder(),
                              ),
                              child: Text(formatMinutes(endMinutes)),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    const Text(
                      'Operating Days:',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Wrap(
                      spacing: 4,
                      children: List.generate(7, (i) {
                        final dayNum = i + 1;
                        final isSelected = days.contains(dayNum);
                        const dayNames = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
                        return FilterChip(
                          label: Text(dayNames[i]),
                          selected: isSelected,
                          onSelected: (selected) {
                            setDialogState(() {
                              if (selected) {
                                days.add(dayNum);
                              } else {
                                if (days.length > 1) days.remove(dayNum);
                              }
                            });
                          },
                        );
                      }),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: () {
                    final provider = context.read<DutyCycleProvider>();
                    final newCycle = DutyCycle(
                      id:
                          cycle?.id ??
                          'dc-${DateTime.now().millisecondsSinceEpoch}',
                      label: labelController.text.trim().isEmpty
                          ? 'Duty Cycle'
                          : labelController.text.trim(),
                      startMinutes: startMinutes,
                      endMinutes: endMinutes,
                      days: days,
                      isDemo: true,
                    );
                    if (isEditing) {
                      provider.updateCycle(newCycle);
                    } else {
                      provider.addCycle(newCycle);
                    }
                    Navigator.of(ctx).pop();
                  },
                  child: const Text('Apply'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<DutyCycleProvider>();

    final content = provider.isLoading
        ? const Center(child: CircularProgressIndicator())
        : Column(
            children: [
              if (!widget.readOnly)
                Container(
                  color: AppColors.warningSoft,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  child: Row(
                    children: const [
                      Icon(
                        Icons.info_outline,
                        color: AppColors.warning,
                        size: 20,
                      ),
                      SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text(
                          'Firmware Protocol Notice: Remote duty-cycle synchronization is pending firmware v2 protocol implementation.',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: AppColors.warning,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              if (!widget.readOnly)
                Container(
                  color: AppColors.surface,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        provider.hasPendingChanges
                            ? Icons.pending_actions
                            : Icons.verified,
                        color: provider.hasPendingChanges
                            ? AppColors.warning
                            : AppColors.success,
                        size: 20,
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text(
                          provider.hasPendingChanges
                              ? 'Pending changes ready to review & apply'
                              : 'Firmware schedule synchronized (v${provider.configuration?.version ?? 1})',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: provider.hasPendingChanges
                                ? AppColors.warning
                                : AppColors.success,
                          ),
                        ),
                      ),
                      if (provider.hasPendingChanges)
                        ElevatedButton(
                          onPressed: () {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Remote duty-cycle configuration unavailable – awaiting ARU firmware protocol integration.',
                                ),
                              ),
                            );
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                          ),
                          child: const Text('Apply to ARU'),
                        ),
                    ],
                  ),
                ),
              if (widget.readOnly)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.fromLTRB(
                    AppSpacing.md,
                    AppSpacing.md,
                    AppSpacing.md,
                    0,
                  ),
                  padding: const EdgeInsets.all(AppSpacing.md),
                  decoration: BoxDecoration(
                    color: AppColors.infoSoft,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.visibility_outlined, color: AppColors.info),
                      SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text(
                          'Read-only schedule view. Edit operating windows from Configuration.',
                          style: TextStyle(color: AppColors.info),
                        ),
                      ),
                    ],
                  ),
                ),
              _buildTimelineVisualizer(provider.draftCycles),
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  itemCount: provider.draftCycles.length,
                  itemBuilder: (context, index) {
                    final cycle = provider.draftCycles[index];
                    return _buildDutyCycleCard(cycle);
                  },
                ),
              ),
            ],
          );
    if (widget.embedded) {
      return ColoredBox(color: AppColors.background, child: content);
    }
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Duty Cycle Management'),
        actions: [
          if (!widget.readOnly)
            IconButton(
              icon: const Icon(Icons.add),
              tooltip: 'Add Duty Cycle',
              onPressed: () => _showAddEditDialog(),
            ),
        ],
      ),
      body: content,
    );
  }

  Widget _buildTimelineVisualizer(List<DutyCycle> cycles) {
    return Container(
      margin: const EdgeInsets.all(AppSpacing.md),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: const [
              Text(
                '24h Schedule Timeline',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
              ),
              Text(
                'Active Windows',
                style: TextStyle(
                  color: AppColors.primary,
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Container(
            height: 24,
            decoration: BoxDecoration(
              color: AppColors.surfaceAlt,
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: AppColors.border),
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                return Stack(
                  children: cycles.where((c) => c.enabled).map((c) {
                    final left = (c.startMinutes / 1440) * width;
                    final right = (c.endMinutes / 1440) * width;
                    final w = (right - left).clamp(4.0, width);
                    return Positioned(
                      left: left,
                      width: w,
                      top: 0,
                      bottom: 0,
                      child: Container(
                        decoration: BoxDecoration(
                          color: AppColors.primary.withValues(alpha: 0.85),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    );
                  }).toList(),
                );
              },
            ),
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: const [
              Text(
                '00:00',
                style: TextStyle(fontSize: 10, color: AppColors.textMuted),
              ),
              Text(
                '06:00',
                style: TextStyle(fontSize: 10, color: AppColors.textMuted),
              ),
              Text(
                '12:00',
                style: TextStyle(fontSize: 10, color: AppColors.textMuted),
              ),
              Text(
                '18:00',
                style: TextStyle(fontSize: 10, color: AppColors.textMuted),
              ),
              Text(
                '24:00',
                style: TextStyle(fontSize: 10, color: AppColors.textMuted),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDutyCycleCard(DutyCycle cycle) {
    final provider = context.read<DutyCycleProvider>();
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppColors.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        cycle.label,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${Formatters.clock(cycle.startMinutes * 60)}  →  ${Formatters.clock(cycle.endMinutes * 60)}',
                        style: const TextStyle(
                          fontSize: 13,
                          color: AppColors.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                if (widget.readOnly)
                  Chip(
                    avatar: Icon(
                      cycle.enabled ? Icons.check : Icons.pause,
                      size: 16,
                      color: cycle.enabled
                          ? AppColors.success
                          : AppColors.textMuted,
                    ),
                    label: Text(cycle.enabled ? 'Active' : 'Inactive'),
                  )
                else
                  Switch(
                    value: cycle.enabled,
                    activeThumbColor: AppColors.primary,
                    onChanged: (val) {
                      provider.toggleCycle(cycle.id, val);
                    },
                  ),
              ],
            ),
            const Divider(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Days: ${cycle.days.length == 7 ? "Everyday" : "${cycle.days.length} days/week"}',
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
                if (!widget.readOnly)
                  Row(
                    children: [
                      IconButton(
                        icon: const Icon(Icons.edit_outlined, size: 20),
                        onPressed: () => _showAddEditDialog(cycle),
                      ),
                      IconButton(
                        icon: const Icon(
                          Icons.delete_outline,
                          size: 20,
                          color: AppColors.danger,
                        ),
                        onPressed: () {
                          provider.deleteCycle(cycle.id);
                        },
                      ),
                    ],
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
