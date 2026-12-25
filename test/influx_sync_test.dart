import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/sync/data/influx_sync.dart';
import 'package:its_mai_life/features/trackers/data/measurements.dart';
import 'package:its_mai_life/features/trackers/data/sleep_nights.dart';
import 'package:its_mai_life/features/wearables/data/strap_series.dart';
import 'package:its_mai_life/services/backup_archive.dart';
import 'package:its_mai_life/services/health_sync.dart';

import 'support/app_harness.dart';

void main() {
  useEmptyStore();
  tearDown(() async {
    InfluxSync.stop();
    await InfluxSync.run(from: AppClock.today()); // let a run started by save finish
    InfluxSync.send = null;
  });

  test('line protocol escapes names, tags and strings', () {
    final at = DateTime.fromMillisecondsSinceEpoch(1700000000000);
    expect(
      LineProtocol.point('m_drink', {'tag': 'Flat white, large', 'x': ''}, {'value': 2.0, 'note': 'he said "hi"'}, at),
      r'm_drink,tag=Flat\ white\,\ large value=2.0,note="he said \"hi\"" 1700000000',
    );
    expect(
      LineProtocol.point('habit', const {}, {'done': true, 'n': 3, 'none': null}, at),
      'habit done=true,n=3i 1700000000',
    );
    expect(LineProtocol.point('x', const {}, {'none': null}, at), isNull);
  });

  test('everything goes out, in chunks, and the token stays out of backups', () async {
    final today = AppClock.today();
    await Measurements.save(
      MeasureType.meal,
      Measurement(id: 'm1', at: today.add(const Duration(hours: 12)), value: 1, tag: 'Pasta'),
    );
    await HeartDays.save({today.dayKey: const HeartDay(resting: 52, hrv: 55)});
    await SleepNights.save([
      SleepNight(
        day: today.dayKey,
        start: today.subtract(const Duration(hours: 1)),
        end: today.add(const Duration(hours: 6)),
        asleepMinutes: 400,
      ),
    ]);
    await StrapSeriesStore.add({
      today.dayKey: const StrapSeries(stress: [(minute: 600, value: 30), (minute: 601, value: 35)]),
    });
    final bodies = <String>[];
    InfluxSync.send = (c, body) async {
      bodies.add(body);
      return 204;
    };
    await InfluxSync.save(
      const InfluxConfig(url: 'https://influx.example.org', org: 'me', bucket: 'life', token: 't0ken', on: true),
    );
    expect(await InfluxSync.run(), isTrue);
    final all = bodies.join('\n');
    expect(all, contains('m_meal,tag=Pasta value=1.0'));
    expect(all, contains('heart_day resting=52.0,hrv=55.0'));
    expect(all, contains('sleep,source=device asleep_min=400.0'));
    expect(all, contains('strap stress=30.0'));
    expect(InfluxSync.lastDay, today.dayKey);
    expect(InfluxSync.lastPoints, greaterThanOrEqualTo(5));
    expect(backupSettingKeys, isNot(contains(InfluxSync.storeKey)));
    expect(
      const InfluxConfig(url: 'https://h:8086/', org: 'o', bucket: 'b').writeUri().toString(),
      'https://h:8086/api/v2/write?org=o&bucket=b&precision=s',
    );
    expect(const InfluxConfig(url: 'http://192.168.1.2:8086', bucket: 'b', token: 't').urlOk, isFalse);
  });

  test('a failed write keeps the last day, so the next run sends it again', () async {
    InfluxSync.send = (c, body) async => 401;
    await HeartDays.save({AppClock.today().dayKey: const HeartDay(resting: 50)});
    final before = InfluxSync.lastAt;
    await InfluxSync.save(const InfluxConfig(url: 'https://h', bucket: 'b', token: 't', on: true));
    expect(await InfluxSync.run(), isFalse);
    expect(InfluxSync.lastAt, before);
    expect(InfluxSync.status.value.$1, InfluxState.failed);
  });
}
