import Foundation

/// Plain explanation of one setting. Meanings follow Kyosho's program and manuals.
struct SettingHelp {
    let what: String
    var lower: String? = nil
    var higher: String? = nil
    var tip: String? = nil
    var standard: String? = nil      // Kyosho's default, as shown in this app
}

private let shared: [String: SettingHelp] = [
    "Steering/Speed": SettingHelp(what: "How fast the steering servo moves to the angle you ask for.",
        lower: "Slower, calmer steering.", higher: "Quicker reaction.", standard: "5 (fast)"),
    "Steering/Punch": SettingHelp(what: "How sharply the servo starts to move.",
        lower: "Softer first movement. Try this if the car is nervous when you start to turn.",
        higher: "Sharper first movement. Too high can make the wheels jitter."),
    "Steering/Dead band": SettingHelp(what: "How far the wheels may be pushed off target before the servo corrects them.",
        lower: "More exact, but the servo can buzz or jitter.", higher: "Calmer, but less exact around straight ahead."),
    "Steering/Damping": SettingHelp(what: "How the servo stops at the target angle. Smooth brakes just before it. Over goes slightly past and comes back.",
        tip: "Towards Smooth if the car weaves on the straight. Towards Over for a sharper feel."),
    "Throttle/Neutral brake": SettingHelp(what: "Braking when you release the trigger (drag brake).",
        lower: "Rolls more freely, keeps speed into fast corners.", higher: "Slows more by itself. Too high can make the rear step out.", standard: "3"),
    "Throttle/Motor time constant": SettingHelp(what: "How hard the motor accelerates from low speed.",
        lower: "Softer, easier to keep grip.", higher: "Stronger acceleration, more wheelspin.", standard: "3"),
    "Throttle/Curve": SettingHelp(what: "Shape of the acceleration after the first pull.",
        lower: "Negative: usually softer first, stronger later.", higher: "Positive: usually stronger early.",
        tip: "Kyosho does not explain the directions, so try them on track."),
    "Throttle/Maximum speed": SettingHelp(what: "Limit on motor speed.",
        lower: "Easier to place the car, less heat.", higher: "More top speed.", standard: "Normal"),
    "Throttle/Neutral range": SettingHelp(what: "How much trigger movement around the center does nothing.",
        lower: "Narrow: reacts sooner. Reverse can be hard to engage if neutral is slightly off.",
        higher: "Wide: neutral is found more reliably, including for reverse.", standard: "Mid"),
]

private let veHelp: [String: SettingHelp] = [
    "Steering/Gain": SettingHelp(what: "How strongly the servo holds its position against outside forces.",
        lower: "Softer and calmer.", higher: "Holds its line better in fast corners. Can jitter.", standard: "Mid"),
    "Throttle/Reverse timing": SettingHelp(what: "Wait in neutral before reverse works.",
        lower: "Reverse engages sooner (1 is no wait).", higher: "More time to brake without going into reverse.", standard: "4"),
    "Throttle/Starting punch": SettingHelp(what: "First kick of the motor when you start to pull the trigger.",
        lower: "Gentler start, less wheelspin.", higher: "Harder start.", standard: "3"),
    "Throttle/Battery save": SettingHelp(what: "Battery protection. Kyosho's program turns it on in its LiPo values and off for NiMH.",
        tip: "Off for four AAA NiMH cells. Kyosho lists only AAA cells for this car.", standard: "Off"),
    "Gyro/Steering gain": SettingHelp(what: "How much the gyro corrects the steering in a slide.",
        lower: "Less help, turns more freely.", higher: "More correction.", tip: "Does nothing unless the separate gyro board is fitted.", standard: "90"),
    "Gyro/Throttle gain": SettingHelp(what: "How much the gyro acts on the throttle.",
        lower: "Less help.", higher: "More help.", tip: "Does nothing unless the separate gyro board is fitted.", standard: "60"),
]
private let veStandards = ["Steering/Punch": "2", "Steering/Dead band": "Mid", "Steering/Damping": "Over", "Throttle/Curve": "Negative"]

private let evo2Help: [String: SettingHelp] = [
    "Steering/Power L": SettingHelp(what: "Steering force for small movements. This is what you use most at high speed.",
        lower: "Softer around straight ahead.", higher: "Holds its line better in fast corners. Too high can jitter or heat the servo.", standard: "3"),
    "Steering/Power H": SettingHelp(what: "Steering force for large movements.",
        lower: "Softer in tight corners.", higher: "Stronger in tight corners, more servo heat.", standard: "4"),
    "Throttle/Motor": SettingHelp(what: "Type of motor fitted.", tip: "Locked in this app: the wrong choice could damage the motor or the board.", standard: "Brushless"),
    "Throttle/Reverse": SettingHelp(what: "Turns reverse on or off. Some races require it off.", standard: "On"),
    "Throttle/Reverse timing": SettingHelp(what: "Wait in neutral before reverse works, counted in radio signals.",
        lower: "Reverse engages sooner. At 1, braking can turn into reverse by mistake.", higher: "More time to brake without going into reverse.",
        tip: "With a Flysky radio such as the Noble NB4 each step is about 3 ms: 17 is 50 ms, 33 is 100 ms, 67 is 200 ms.", standard: "200 ms"),
    "Throttle/Brake feeling": SettingHelp(what: "How braking and reverse respond to the trigger.",
        lower: "Changes how braking and reverse build up. Kyosho does not say in which direction.", higher: "87 is the highest value Kyosho allows.", standard: "87"),
    "Throttle/Starting punch": SettingHelp(what: "First kick of the motor when you start to pull the trigger.",
        lower: "Gentler start, less wheelspin.", higher: "Harder start."),
    "Throttle/Motor type": SettingHelp(what: "Limits motor speed for a certain motor. Free means no limit.",
        tip: "Change it only if your race class needs a limit.", standard: "Free"),
    "Throttle/Motor timing": SettingHelp(what: "Motor timing. Usually trades heat for top speed.",
        lower: "Cooler.", higher: "Usually more top speed and more heat. Check the motor after a few minutes.", standard: "0"),
    "Throttle/Battery limit": SettingHelp(what: "Probably the low battery protection level.", tip: "Read-only: Kyosho's program has no control for it."),
    "Throttle/Brake constant": SettingHelp(what: "Probably how quickly braking builds up.", tip: "Read-only: Kyosho's program has no control for it.", standard: "10"),
    "Gyro/Steering effect": SettingHelp(what: "How much the gyro corrects the steering in a slide.",
        lower: "Less help, turns more freely.", higher: "More correction.",
        tip: "Kyosho: counts only with a 2-channel radio. With more channels, an extra channel controls it.", standard: "35%"),
    "Gyro/Throttle effect": SettingHelp(what: "How much the gyro acts on the throttle.",
        lower: "Less help.", higher: "More help.",
        tip: "Kyosho: counts only with a 2-channel radio. With more channels, an extra channel controls it.", standard: "30%"),
]
private let evo2Standards = ["Steering/Punch": "10", "Steering/Dead band": "3", "Steering/Damping": "Mid", "Throttle/Curve": "Flat"]

extension Backup {
    func help(_ f: Field) -> SettingHelp? {
        guard var h = (model == .ve ? veHelp : evo2Help)[f.id] ?? shared[f.id] else { return nil }
        if h.standard == nil { h.standard = (model == .ve ? veStandards : evo2Standards)[f.id] }
        if model == .evo2, let v = evo2Version {
            if f.id == "Throttle/Starting punch" { h.standard = v >= 11 ? "10" : "2" }
            if f.id == "Throttle/Battery limit" { h.standard = v >= 11 ? "91" : "10" }
        }
        return h
    }

    /// Kyosho's default for a setting this app may write. Nil when it depends on the radio (EVO2 reverse timing).
    func factoryValue(_ f: Field) -> UInt8? {
        guard !f.locked, let name = help(f)?.standard else { return nil }
        return (UInt8.min...UInt8.max).first { f.allows($0) && f.text($0) == name }
    }
    /// The changes that bring this car to Kyosho's defaults. Calibration and locked settings are not included.
    func factoryEdits() throws -> Edits {
        guard writable else { throw ICSError.notWritable }
        return Edits(uniqueKeysWithValues: fields.compactMap { f in
            guard let v = factoryValue(f), v != value(f) else { return nil }
            return (f.id, v)
        })
    }
}
