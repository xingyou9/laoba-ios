import Foundation
import CoreMotion
import Combine

/// 摇晃手机检测步频：读取加速度计，高通滤波后做峰值检测，估算每分钟步数（BPM）。
/// 仅在应用前台时工作；未授权运动数据时不会报错，只是无法得到检测值。
final class MotionCadence: ObservableObject {
    @Published var isRunning = false
    @Published var detectedBPM: Double = 0
    @Published var isAvailable = true

    private let motion = CMMotionManager()
    private var gravityFiltered: Double = 0
    private var lastStepTime: TimeInterval = 0
    private var smoothedInterval: Double = 0

    func start() {
        guard !isRunning else { return }
        guard motion.isAccelerometerAvailable else {
            isAvailable = false
            return
        }
        isAvailable = true
        isRunning = true
        detectedBPM = 0
        gravityFiltered = 0
        lastStepTime = 0
        smoothedInterval = 0
        motion.accelerometerUpdateInterval = 0.02
        motion.startAccelerometerUpdates(to: .main) { [weak self] data, _ in
            guard let self, let data else { return }
            self.process(z: data.acceleration.z, t: data.timestamp)
        }
    }

    func stop() {
        motion.stopAccelerometerUpdates()
        isRunning = false
    }

    private func process(z: Double, t: TimeInterval) {
        // 低通估计重力分量，z - gravityFiltered 即动态加速度
        gravityFiltered = gravityFiltered * 0.92 + z * 0.08
        let dynamic = z - gravityFiltered
        let magnitude = abs(dynamic)

        guard magnitude > 0.28 else { return }
        guard lastStepTime > 0 else {
            lastStepTime = t
            return
        }
        let interval = t - lastStepTime
        guard interval >= 0.22, interval <= 1.8 else {
            if interval > 1.8 { lastStepTime = t }
            return
        }
        lastStepTime = t
        smoothedInterval = smoothedInterval == 0 ? interval : smoothedInterval * 0.8 + interval * 0.2
        var bpm = 60.0 / smoothedInterval
        if bpm < 60 { bpm = 60 }
        if bpm > 240 { bpm = 240 }
        detectedBPM = detectedBPM == 0 ? bpm : detectedBPM * 0.7 + bpm * 0.3
    }
}

/// 自然步频：在基线上叠加缓慢波动与偶尔的停顿/加速，避免机械等间隔。
struct NaturalCadence {
    private var phase: Double = 0
    private var targetFactor: Double = 1.0
    private var factor: Double = 1.0

    mutating func reset() {
        phase = 0
        targetFactor = 1.0
        factor = 1.0
    }

    /// 返回下一个节拍间隔（秒）
    mutating func nextInterval(baseBPM: Double) -> Double {
        // 每拍推进一步，波动周期约 8~12 拍
        phase += Double.random(in: 0.45...0.75)
        if phase > Double.pi * 2 { phase -= Double.pi * 2 }
        if Double.random(in: 0...1) < 0.08 {
            targetFactor = Double.random(in: 0.88...1.10)
        }
        factor += (targetFactor - factor) * 0.12
        let wave = 1.0 + 0.045 * sin(phase) + 0.02 * sin(phase * 2.3 + 1.1)
        let jitter = Double.random(in: -0.018...0.018)
        let bpm = min(240, max(90, baseBPM * factor * wave * (1 + jitter)))
        return 60.0 / bpm
    }

    /// 长时间停顿（等红灯、看手机）的概率
    func shouldPause() -> Bool {
        Double.random(in: 0...1) < 0.015
    }
}
