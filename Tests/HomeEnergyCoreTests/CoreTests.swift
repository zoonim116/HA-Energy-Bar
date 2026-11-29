import XCTest
@testable import HomeEnergyCore

final class CoreTests: XCTestCase {
    private func power(_ name: String, _ w: String, unit: String = "W") -> HAEntity {
        HAEntity(w, ["unit_of_measurement": unit, "device_class": "power", "friendly_name": name])
    }

    func testDetectsSolarmanNamesAndMicroinverter() {
        let states: [String: HAEntity] = [
            "sensor.inverter_pv_power": power("Inverter PV Power", "6420"),
            "sensor.inverter_pv1_power": power("Inverter PV1 Power", "3310"),
            "sensor.inverter_pv2_power": power("Inverter PV2 Power", "3110"),
            "sensor.inverter_load_power": power("Inverter Load Power", "3080"),
            "sensor.inverter_grid_power": power("Inverter Grid Power", "340"),
            "sensor.inverter_battery_power": power("Inverter Battery Power", "1200"),
            "sensor.inverter_battery_soc": HAEntity("78", ["unit_of_measurement": "%", "device_class": "battery"]),
            "sensor.phone_battery_level": HAEntity("55", ["unit_of_measurement": "%", "device_class": "battery"]),
            "sensor.hoymiles_ac_power": power("Hoymiles AC Power", "800"),
            "select.inverter_gen_port_mode": HAEntity("Micro INV Input", ["options": ["Generator Input", "SmartLoad Output", "Micro INV Input"]]),
        ]
        let r = detectEntities(states)
        XCTAssertEqual(r[.pv], "sensor.inverter_pv_power")
        XCTAssertEqual(r[.pv1], "sensor.inverter_pv1_power")
        XCTAssertEqual(r[.load], "sensor.inverter_load_power")
        XCTAssertEqual(r[.batterySoc], "sensor.inverter_battery_soc")
        XCTAssertEqual(r[.microPower], "sensor.hoymiles_ac_power")
        XCTAssertEqual(r[.genPortMode], "select.inverter_gen_port_mode")

        let s = buildSnapshot(states, roles: r, batteryChargePositive: true, gridImportPositive: true)
        XCTAssertEqual(s.pv!, 6.42, accuracy: 1e-9)
        XCTAssertEqual(s.genSource, .micro)
        XCTAssertEqual(s.gen!, 0.8, accuracy: 1e-9)
        XCTAssertEqual(s.soc, 78)
        XCTAssertFalse(s.hasCar)
    }

    func testOverrideWinsWhenItExists() {
        let states = ["sensor.a_pv_power": power("A PV Power", "1"), "sensor.my_sun": power("x", "2")]
        XCTAssertEqual(detectEntities(states, overrides: [.pv: "sensor.my_sun"])[.pv], "sensor.my_sun")
        XCTAssertEqual(detectEntities(states, overrides: [.pv: "sensor.gone"])[.pv], "sensor.a_pv_power")
    }

    func testCompressedEvents() {
        var e: [String: HAEntity] = [:]
        applyEntityEvent(&e, ["a": ["sensor.x": ["s": "100", "a": ["unit_of_measurement": "W", "foo": 1]]]])
        applyEntityEvent(&e, ["c": ["sensor.x": ["+": ["s": "250"], "-": ["a": ["foo"]]]]])
        XCTAssertEqual(e["sensor.x"]?.state, "250")
        XCTAssertNil(e["sensor.x"]?.attributes["foo"])
        XCTAssertEqual(e["sensor.x"]?.kilowatts, 0.25)
        applyEntityEvent(&e, ["r": ["sensor.x"]])
        XCTAssertNil(e["sensor.x"])
    }

    func testSignLearnerFlipsGrid() {
        let l = SignLearner()
        // Real: pv 2, load 3, import 1 reported as −1 (inverter uses + = export).
        for _ in 0..<5 { l.observe(pv: 2, load: 3, grid: -1, battery: 0) }
        XCTAssertFalse(l.gridImportPositive(true))
    }

    func testTotalsFallBackToHomeConsumption() {
        var m = EnergyMeters()
        m.pv = ["a", "b"]; m.imports = ["i"]; m.exports = ["x"]
        let t = m.totals { ["a": 10, "b": 2, "i": 3, "x": 5][$0] }
        XCTAssertEqual(t.generation, 12)
        XCTAssertEqual(t.consumption, 10)
    }

    func testEnergyPrefs() {
        let p = EnergyPrefs.parse(["energy_sources": [
            ["type": "solar", "stat_energy_from": "sensor.pv_today"],
            ["type": "grid", "flow_from": [["stat_energy_from": "sensor.imp"]], "flow_to": [["stat_energy_to": "sensor.exp"]]],
        ]])
        XCTAssertEqual(p.solar, ["sensor.pv_today"])
        XCTAssertEqual(p.gridImport, ["sensor.imp"])
        XCTAssertEqual(p.gridExport, ["sensor.exp"])
    }
}
