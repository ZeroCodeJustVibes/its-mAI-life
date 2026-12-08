// its mAI life: the route of a workout on an OpenStreetMap map, and ways
// to open it in a map app.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/routing/app_navigator.dart';
import 'package:its_mai_life/features/special/data/workout_series.dart';

const _routeColor = Color(0xFFFF6D00);

List<LatLng> _points(GpsTrack track) => [
  for (final (_, lat, lon) in track.points) LatLng(lat, lon),
];

/// The map itself; [interactive] lets it pan and zoom.
class RouteMap extends StatelessWidget {
  const RouteMap({super.key, required this.track, this.interactive = false});

  final GpsTrack track;
  final bool interactive;

  @override
  Widget build(BuildContext context) {
    final pts = _points(track);
    final bounds = LatLngBounds.fromPoints(pts);
    return FlutterMap(
      options: MapOptions(
        initialCameraFit: CameraFit.bounds(
          bounds: bounds,
          padding: const EdgeInsets.all(28),
          maxZoom: 17,
        ),
        interactionOptions: InteractionOptions(
          flags: interactive
              ? InteractiveFlag.all & ~InteractiveFlag.rotate
              : InteractiveFlag.none,
        ),
      ),
      children: [
        TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'life.itsmai.app',
          maxZoom: 19,
        ),
        PolylineLayer(
          polylines: [
            Polyline(
              points: pts,
              strokeWidth: 4,
              color: _routeColor,
              borderStrokeWidth: 1.5,
              borderColor: Colors.white,
            ),
          ],
        ),
        MarkerLayer(
          markers: [
            _dot(pts.first, const Color(0xFF30D158)),
            _dot(pts.last, const Color(0xFFFF3B30)),
          ],
        ),
        // OpenStreetMap's tiles ask for this credit.
        Align(
          alignment: Alignment.bottomRight,
          child: GestureDetector(
            onTap: () => launchUrl(
              Uri.parse('https://www.openstreetmap.org/copyright'),
              mode: LaunchMode.externalApplication,
            ),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
              color: Colors.white.withValues(alpha: 0.75),
              child: const Text(
                '© OpenStreetMap',
                style: TextStyle(fontSize: 10, color: Colors.black87),
              ),
            ),
          ),
        ),
      ],
    );
  }

  static Marker _dot(LatLng at, Color color) => Marker(
    point: at,
    width: 16,
    height: 16,
    child: Container(
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 2.5),
      ),
    ),
  );
}

/// A small map on the workout page; a tap opens it full screen.
class RouteMapCard extends StatelessWidget {
  const RouteMapCard({
    super.key,
    required this.track,
    required this.start,
    required this.title,
  });

  final GpsTrack track;
  final DateTime start;
  final String title;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: SizedBox(
            height: 200,
            child: Stack(
              children: [
                Positioned.fill(child: RouteMap(track: track)),
                Positioned.fill(
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: () => AppNavigator.push(
                        RouteMapPage(track: track, start: start, title: title),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 8,
                  right: 8,
                  child: IgnorePointer(
                    child: Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        LucideIcons.maximize2,
                        size: 16,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 4,
          children: [
            TextButton.icon(
              onPressed: () => openInMapApp(track),
              icon: const Icon(LucideIcons.mapPinned, size: 16),
              label: Text(l.wd_map_open),
            ),
            TextButton.icon(
              onPressed: () => shareGpx(track, start, title),
              icon: const Icon(LucideIcons.share2, size: 16),
              label: Text(l.wd_map_gpx),
            ),
          ],
        ),
      ],
    );
  }
}

class RouteMapPage extends StatelessWidget {
  const RouteMapPage({
    super.key,
    required this.track,
    required this.start,
    required this.title,
  });

  final GpsTrack track;
  final DateTime start;
  final String title;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [
          IconButton(
            tooltip: l.wd_map_open,
            onPressed: () => openInMapApp(track),
            icon: const Icon(LucideIcons.mapPinned),
          ),
          IconButton(
            tooltip: l.wd_map_gpx,
            onPressed: () => shareGpx(track, start, title),
            icon: const Icon(LucideIcons.share2),
          ),
        ],
      ),
      body: RouteMap(track: track, interactive: true),
    );
  }
}

/// Opens a map app at the start of the route.
Future<void> openInMapApp(GpsTrack track) async {
  final (_, lat, lon) = track.points.first;
  final at = '${lat.toStringAsFixed(6)},${lon.toStringAsFixed(6)}';
  final geo = Uri.parse('geo:$at?q=$at');
  if (!await launchUrl(geo, mode: LaunchMode.externalApplication)) {
    await launchUrl(
      Uri.parse('https://www.openstreetmap.org/?mlat=$lat&mlon=$lon#map=15/$lat/$lon'),
      mode: LaunchMode.externalApplication,
    );
  }
}

/// Shares the route as a GPX file, which map and sport apps open.
Future<void> shareGpx(GpsTrack track, DateTime start, String title) async {
  final dir = await getTemporaryDirectory();
  final stamp = start.toIso8601String().substring(0, 16).replaceAll(':', '-');
  final file = File('${dir.path}/workout-$stamp.gpx');
  await file.writeAsString(track.toGpx(start, name: title));
  await Share.shareXFiles([
    XFile(file.path, mimeType: 'application/gpx+xml'),
  ]);
}
