import 'package:material_ui/material_ui.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_theme.dart';
import '../../providers/base_station_provider.dart';
import '../../providers/device_provider.dart';

class DeviceMapTab extends StatelessWidget {
  const DeviceMapTab({super.key});

  @override
  Widget build(BuildContext context) {
    final arus = context.watch<DeviceProvider>().devices;
    final bases = context.watch<BaseStationProvider>().baseStations;
    final markers = <Marker>[
      for (final base in bases)
        if (base.hasLocation)
          _marker(
            point: LatLng(base.latitude!, base.longitude!),
            color: AppColors.primary,
            icon: Icons.cell_tower,
            label: base.name,
            status: base.isOnline ? 'Online' : 'Offline',
          ),
      for (final aru in arus)
        if (aru.status.hasLocation)
          _marker(
            point: LatLng(aru.status.latitude!, aru.status.longitude!),
            color: aru.isOnline ? AppColors.success : AppColors.textMuted,
            icon: Icons.sensors,
            label: aru.name,
            status: aru.isOnline ? 'Online' : 'Offline',
          ),
    ];

    final center = markers.isNotEmpty
        ? markers.first.point
        : const LatLng(7.8731, 81.0);

    return Stack(
      children: [
        FlutterMap(
          options: MapOptions(
            initialCenter: center,
            initialZoom: markers.isEmpty ? 7 : 13,
          ),
          children: [
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'com.aviora.bird_monitoring_app',
            ),
            MarkerLayer(markers: markers),
          ],
        ),
        Positioned(
          left: AppSpacing.md,
          right: AppSpacing.md,
          top: AppSpacing.md,
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.sm),
              child: Row(
                children: [
                  const Icon(Icons.map_outlined, color: AppColors.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      markers.isEmpty
                          ? 'No device coordinates available yet'
                          : '${markers.length} live device locations',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  const Icon(Icons.touch_app, size: 16),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  static Marker _marker({
    required LatLng point,
    required Color color,
    required IconData icon,
    required String label,
    required String status,
  }) {
    return Marker(
      point: point,
      width: 150,
      height: 64,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(6),
              boxShadow: const [
                BoxShadow(blurRadius: 3, color: Colors.black26),
              ],
            ),
            child: Text(
              '$label · $status',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600),
            ),
          ),
          Icon(icon, color: color, size: 30),
        ],
      ),
    );
  }
}
