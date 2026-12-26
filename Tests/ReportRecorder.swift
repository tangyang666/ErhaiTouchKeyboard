// SPDX-License-Identifier: BSD-2-Clause-Patent
import Foundation

/// The transport is replaced after serialization, so tests exercise the same
/// snapshot-to-HID path and consumer release scheduling as production.
final class ReportRecorder {
    var reports: [[UInt8]] = []
    var reportTimes: [TimeInterval] = []
    var failNext = false
    lazy var bridge = OPDTouchBridge(reportHandler: { [weak self] data in
        guard let self else { return false }
        if self.failNext { self.failNext = false; return false }
        self.reportTimes.append(ProcessInfo.processInfo.systemUptime)
        self.reports.append(Array(data))
        return true
    })
    var sentReports: [(mods: UInt8, keys: [UInt8])] {
        reports.filter { $0.count == 9 && $0[0] == 1 }.map { ($0[1], $0.dropFirst(3).filter { $0 != 0 }) }
    }
    func emittedUsages() -> [UInt8] { sentReports.flatMap(\.keys) }
}
