// Renewal date edge cases. Run:
//   swiftc -o /tmp/renewal-check Shared/Models.swift Scripts/renewal-check/main.swift && /tmp/renewal-check
import Foundation
var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "Europe/Istanbul")!
let f = DateFormatter(); f.calendar = cal; f.timeZone = cal.timeZone; f.dateFormat = "yyyy-MM-dd"
func d(_ s: String) -> Date { f.date(from: s)! }
var fails = 0
func check(_ anchor: String, _ period: BillingPeriod, _ expect: [String]) {
    var s = Subscription(); s.nextRenewal = d(anchor); s.period = period
    let got = (0..<expect.count).map { f.string(from: s.renewal(cycle: $0, calendar: cal)!) }
    let ok = got == expect; if !ok { fails += 1 }
    print(ok ? "OK  " : "FAIL", anchor, got)
}
check("2027-01-31", .monthly, ["2027-01-31","2027-02-28","2027-03-31","2027-04-30","2027-05-31"])
check("2028-01-31", .monthly, ["2028-01-31","2028-02-29","2028-03-31"])   // leap year
check("2027-01-30", .monthly, ["2027-01-30","2027-02-28","2027-03-30"])   // Apple's documented example
check("2026-11-28", .monthly, ["2026-11-28","2026-12-28","2027-01-28","2027-02-28","2027-03-28"])
check("2028-02-29", .yearly, ["2028-02-29","2029-02-28","2030-02-28","2032-02-29"].prefix(3).map{$0})
// upcoming: anchor Jan 31, "today" Mar 5 → Mar 31 (not Mar 28)
var s = Subscription(); s.nextRenewal = d("2027-01-31"); s.period = .monthly
let up = f.string(from: s.upcomingRenewal(now: d("2027-03-05"), calendar: cal)!)
print(up == "2027-03-31" ? "OK  " : "FAIL", "upcoming after Feb:", up); if up != "2027-03-31" { fails += 1 }
// renewal day itself counts as upcoming
let same = f.string(from: s.upcomingRenewal(now: d("2027-02-28"), calendar: cal)!)
print(same == "2027-02-28" ? "OK  " : "FAIL", "on renewal day:", same); if same != "2027-02-28" { fails += 1 }
print(fails == 0 ? "ALL PASSED" : "\(fails) FAILED")
exit(fails == 0 ? 0 : 1)
