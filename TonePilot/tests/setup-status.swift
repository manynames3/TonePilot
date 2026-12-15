// Use the same completion gate, sidebar status and collapsed rows as SetupView.
import Foundation

@main
struct SetupStatusCheck {
    @MainActor static func main() throws {
        let model = AppModel()
        let samples = CommandLine.arguments.dropFirst()
        precondition(samples.count == 4, "Provide custom, stopped, unconfirmed and failed-ping doctor reports")
        for (index, file) in samples.enumerated() {
            let data = try Data(contentsOf: URL(fileURLWithPath: file))
            let report = try JSONDecoder().decode(DoctorReport.self, from: data)
            model.doctor = report
            let connected = index == 0
            precondition(model.ready == connected)
            precondition(report.connection?.ok == connected)
            let visible = report.visibleChecks(showPassed: false)
            if connected {
                precondition(visible.contains { $0.id == "plugin-version" && !$0.required })
                precondition(report.compatibilityNotice != nil)
                precondition(!visible.contains { $0.ok })
                model.operation = Operation(kind: .doctor, title: "Checking")
                precondition(!model.ready)
                model.operation = nil
            } else {
                precondition(visible.contains { $0.id == "live-bridge" && $0.required && !$0.ok })
                precondition(visible.first?.ok == false)
                precondition(report.compatibilityNotice == nil)
            }
            precondition(report.visibleChecks(showPassed: true).count == report.checks.count)
        }
        print("Setup gate and visible checks passed for all four reports")
    }
}
