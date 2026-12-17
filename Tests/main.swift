// Run with ./test.sh. Each area lives in its own file; shared helpers are in Support.swift.
import Foundation

// The time zone matrix in test.sh only means something if TZ is honored.
let requestedZone = ProcessInfo.processInfo.environment["TZ"]
check(requestedZone == nil || (TimeZone.current.identifier == requestedZone && cal.timeZone.identifier == requestedZone),
      "a TZ override reaches both the current and the autoupdating time zone")

testPricing()
testPeriods()
try testScanner()
try testScanWindow()
testHistoryPoints()
testBudget()
testFormat()
testEasterEgg()
testConfigModel()
testReadings()
testResolve()
testDescriptions()
testPresets()
testConfigCodec()
testConfigStore()
testPlanPrompt()

print(failures == 0 ? "All checks passed." : "\(failures) check(s) failed.")
exit(failures == 0 ? 0 : 1)
