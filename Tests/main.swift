// Run with ./test.sh. Each area lives in its own file; shared helpers are in Support.swift.
import Foundation

testPricing()
testPeriods()
try testScanner()
try testScanWindow()
testHistoryPoints()
testBudget()
testFormat()
testEasterEgg()
testConfigModel()
testConfigCodec()
testConfigStore()

print(failures == 0 ? "All checks passed." : "\(failures) check(s) failed.")
exit(failures == 0 ? 0 : 1)
