// The figures the public home page shows, taken from the contest dataset as installed (data as of Fri 11 Dec 2026).
// The home page needs no login, so it cannot call the APIs; the desk pages read the same numbers live.
export const FIG = {
  asOf: "Fri 11 Dec 2026",
  christmasOrders: 216,
  asPromised: 134,
  plan: 204,
  withDecisions: 216,
  shipEarly: 12,
  repromise: 82,
  repromiseCustomers: 10,
  openOrders: 504,
  christmasBaskets: 343,
  transitDays: 4,
  capacity: 295,
  lastPackDay: "Sun 20 Dec",
  decisions: 22,
  stress: {
    suppliersAtWorst: 216, dampLotsLost: 216, both: 216, dampLots: 100, holdsUpTo: 12,
    // Christmas orders in time with every open delivery 0 to 14 days late, without and with the damp lots.
    lateBy: [216, 216, 216, 216, 216, 216, 216, 216, 216, 216, 216, 216, 216, 143, 143],
    lateByDamp: [216, 216, 216, 216, 216, 216, 216, 216, 216, 216, 216, 216, 216, 77, 51],
  },
  worstSlip: 6,
  openReceipts: 527,
  shipments: { onTime: 1381, total: 1667 },
  suppliers: [
    ["Ribbon & Box Packaging", 97.4], ["North Pole Confections", 94.4], ["Harvest Hollow Nut Co.", 92.7],
    ["Cocoa Ridge Chocolatiers", 89.5], ["Golden Oven Bakery", 63.7], ["Prairie Crunch Snacks", 59.6],
  ] as [string, number][],
  zones: [
    { name: "Receiving dock", peak: 100, hours: 20, lots: 21 },
    { name: "North wall racks", peak: 100, hours: 12, lots: 28 },
    { name: "Main racks", peak: 86, hours: 9, lots: 51 },
    { name: "Climate room", peak: 50, hours: 0, lots: 0 },
  ],
  lots: {
    item: "Dark Chocolate Santas",
    ships: { lot: "PART008-20270111-01", expires: "11 Jan", units: 60 },
    skipped: [["PART008-20261209-01", "9 Dec", "expired"], ["PART008-20261220-01", "20 Dec", "9 days left"],
              ["PART008-20261221-01", "21 Dec", "10 days left"], ["PART008-20261224-01", "24 Dec", "13 days left"]] as [string, string, string][],
  },
  // Baskets packed each day from the data's day to Christmas Eve: [day of December, all baskets, wanted by Christmas].
  days: [[11, 139, 139], [12, 19, 19], [13, 13, 13], [14, 31, 31], [15, 13, 13], [16, 19, 19], [17, 30, 30],
         [18, 24, 21], [19, 23, 18], [20, 56, 40], [21, 10, 0], [22, 15, 0], [23, 17, 0], [24, 26, 0]] as [number, number, number][],
};
