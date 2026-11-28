// The generated counter test was still here, referencing a MyApp class this
// project never had. Pumping the real app is not a useful smoke test either:
// PlantGuardApp expects Firebase.initializeApp() to have run, which it has
// not inside a test harness, so it would fail for reasons unrelated to the
// code under test.
//
// These cover the pure logic worth protecting instead - the responsive
// sizing every screen depends on, and the signal-strength maths that decides
// where a device is drawn on the radar.

import 'package:flutter_test/flutter_test.dart';

import 'package:plantguard/app_ui.dart';
import 'package:plantguard/device_service.dart';

void main() {
  group('AppMetrics.s', () {
    test('returns the Figma value at the reference width', () {
      // The reference frame is 390pt wide, so a 390pt-wide screen should get
      // the Figma number back unchanged.
      expect(AppMetrics.s(390, 24), closeTo(24, 0.001));
    });

    test('scales proportionally on a wider screen', () {
      expect(AppMetrics.s(780, 24), closeTo(48, 0.001));
    });
  });

  group('DiscoveredDevice.nearness', () {
    test('a strong signal sits near the centre of the radar', () {
      const DiscoveredDevice near =
          DiscoveredDevice(id: 'a', name: 'A', rssi: -40);
      expect(near.nearness, lessThan(0.3));
    });

    test('a weak signal sits out near the rim', () {
      const DiscoveredDevice far =
          DiscoveredDevice(id: 'b', name: 'B', rssi: -90);
      expect(far.nearness, greaterThan(0.8));
    });

    test('stays inside the ring even for absurd values', () {
      // Clamped at both ends so a dot can never land under the centre badge
      // or outside the outermost ring.
      const DiscoveredDevice touching =
          DiscoveredDevice(id: 'c', name: 'C', rssi: 0);
      const DiscoveredDevice gone =
          DiscoveredDevice(id: 'd', name: 'D', rssi: -200);
      expect(touching.nearness, inInclusiveRange(0.18, 0.92));
      expect(gone.nearness, inInclusiveRange(0.18, 0.92));
    });

    test('the same id always gets the same angle', () {
      // Otherwise a dot would jump to a new spot on every rebuild.
      expect(DeviceService.angleFor('PG-101'),
          equals(DeviceService.angleFor('PG-101')));
    });
  });
}
