/// The packing plan on paper, for the warehouse floor: a PDF put together from sections the reader
/// picks and orders (Community Idea DPI-I-282, "organize widgets on a list, then print this view
/// in a PDF file").
///
/// <ul>
/// <li><b>scoreboard</b>: Christmas orders on the shelf as promised, as the orders stand and with
/// today's decisions; the stress tests; baskets per day against the packing capacity.</li>
/// <li><b>decisions</b>: the plan's SCO Issues with the status Sam gave them, to tick off.</li>
/// <li><b>humidity</b>: warehouse zones the forecast takes above a part's limit, and the lots there.</li>
/// <li><b>days</b>: one sheet per pack day: deliveries to receive, lots to pick by zone, baskets to
/// pack per order, each with a box to tick.</li>
/// </ul>
/// Everything comes from the same data as GET /plan and GET /plan/day/{day}.
Class TwelveDays.Plan.Sheet
{

Parameter SECTIONS = "scoreboard,decisions,humidity,days";

Parameter FONTDIR = "/usr/share/fonts/truetype/dejavu/";

/// Returns the PDF as bytes. <var>sections</var> is a comma-separated list from SECTIONS, in the
/// order they should print; <var>fromDay</var> and <var>days</var> pick the pack days printed.
ClassMethod Build(sections As %String, fromDay As %String, days As %Integer) As %String [ Language = python ]
{
    import iris, json, os
    from datetime import date, datetime, timedelta, timezone
    from fpdf import FPDF, FontFace

    report = iris.cls("TwelveDays.Plan.Report")
    plan = json.loads(report.Build("", ""))
    summary = plan["summary"]
    as_of = date.fromisoformat(plan["asOf"])
    D = date.fromisoformat
    pack_days = [d for d in plan["days"] if d["day"] >= fromDay][:int(days)]
    fmt = lambda s: D(s).strftime("%a %d %b") if s else "-"
    qty = lambda n: f"{n:,}" if isinstance(n, int) else f"{n:,.2f}"

    INK, MUTED, RULE, PAPER = (30, 30, 30), (105, 105, 105), (200, 200, 200), (244, 244, 241)
    GOOD, WARN, BAD = (46, 125, 50), (191, 120, 0), (183, 28, 28)

    class Sheet(FPDF):
        def footer(self):
            self.set_y(-12)
            self.set_font(BODY, size=7.5)
            self.set_text_color(*MUTED)
            self.cell(0, 5, f"Twelve Days packing plan  |  data as of {as_of:%d %b %Y}  |  printed "
                            f"{datetime.now(timezone.utc):%d %b %Y %H:%M} UTC", align="L")
            self.cell(0, 5, f"Page {self.page_no()} of {{nb}}", align="R")

    pdf = Sheet(orientation="P", unit="mm", format="A4")
    pdf.set_margins(14, 14, 14)
    pdf.set_auto_page_break(True, margin=16)
    pdf.set_title(f"Packing plan as of {as_of:%d %b %Y}")
    font_dir = iris.cls("TwelveDays.Plan.Sheet")._GetParameter("FONTDIR")
    if os.path.exists(font_dir + "DejaVuSans.ttf"):
        pdf.add_font("Body", "", font_dir + "DejaVuSans.ttf")
        pdf.add_font("Body", "B", font_dir + "DejaVuSans-Bold.ttf")
        pdf.add_font("Narrow", "", font_dir + "DejaVuSansCondensed.ttf")
        pdf.add_font("Narrow", "B", font_dir + "DejaVuSansCondensed-Bold.ttf")
        BODY, NARROW, BOX = "Body", "Narrow", "☐"
    else:
        # Without a Unicode font the core fonts only cover Latin-1.
        BODY, NARROW, BOX = "helvetica", "helvetica", "[ ]"
    head_style = FontFace(family=NARROW, emphasis="BOLD", color=INK, fill_color=PAPER, size_pt=8)
    W = pdf.epw

    def title(text, sub=None):
        pdf.set_font(BODY, "B", 15)
        pdf.set_text_color(*INK)
        pdf.cell(0, 8, text, new_x="LMARGIN", new_y="NEXT")
        if sub:
            pdf.set_font(BODY, size=8.5)
            pdf.set_text_color(*MUTED)
            pdf.multi_cell(0, 4.4, sub, align="L", new_x="LMARGIN", new_y="NEXT")
        pdf.ln(3)

    def heading(text, room=40):
        # Keep a heading with at least the first rows under it.
        if pdf.get_y() > pdf.h - pdf.b_margin - room:
            pdf.add_page()
        pdf.set_font(BODY, "B", 10.5)
        pdf.set_text_color(*INK)
        pdf.cell(0, 6, text, new_x="LMARGIN", new_y="NEXT")
        pdf.set_draw_color(*RULE)
        pdf.line(pdf.l_margin, pdf.get_y(), pdf.l_margin + W, pdf.get_y())
        pdf.ln(1.5)

    def note(text):
        pdf.set_font(BODY, size=8)
        pdf.set_text_color(*MUTED)
        pdf.multi_cell(0, 4, text, align="L", new_x="LMARGIN", new_y="NEXT")
        pdf.ln(1)

    def table(widths, head, body, align=None):
        pdf.set_font(NARROW, size=8)
        pdf.set_text_color(*INK)
        pdf.set_draw_color(*RULE)
        pdf.set_fill_color(255, 255, 255)
        with pdf.table(col_widths=widths, headings_style=head_style, line_height=4.6, borders_layout="HORIZONTAL_LINES",
                       text_align=align or "LEFT", padding=(0.8, 1.2), first_row_as_headings=True) as t:
            t.row(head)
            for r in body:
                t.row([str(c) for c in r])
        pdf.ln(3)

    # ---- sections
    def scoreboard():
        pdf.add_page()
        title(f"Packing plan for Christmas, as of {as_of:%A %d %B %Y}",
              f"{summary['christmasOrders']} open store orders were asked for by Christmas Eve. The warehouse packs up to "
              f"{summary['capacity']} baskets a day (the median it shipped in the history) and the longest transit seen is "
              f"{summary['transitDays']} days, so a basket must be packed by {fmt((D(plan['christmasEve']) - timedelta(days=summary['transitDays'])).isoformat())} "
              f"to be on the shelf by Christmas Eve.")
        tiles = [("Promised by Christmas Eve", summary["asPromised"], MUTED),
                 ("On the shelf, orders as they stand", summary["plan"], WARN),
                 ("On the shelf, with today's decisions", summary["withDecisions"], GOOD)]
        tw = (W - 8) / 3
        y = pdf.get_y()
        for i, (label, value, colour) in enumerate(tiles):
            x = pdf.l_margin + i * (tw + 4)
            pdf.set_fill_color(*PAPER)
            pdf.rect(x, y, tw, 24, style="F")
            pdf.set_fill_color(*colour)
            pdf.rect(x, y, 1.4, 24, style="F")
            pdf.set_xy(x + 4, y + 3)
            pdf.set_font(BODY, "B", 20)
            pdf.set_text_color(*INK)
            pdf.cell(tw - 6, 9, f"{value} of {summary['christmasOrders']}")
            pdf.set_xy(x + 4, y + 13)
            pdf.set_font(BODY, size=8)
            pdf.set_text_color(*MUTED)
            pdf.multi_cell(tw - 6, 3.8, label, align="L")
        pdf.set_y(y + 29)
        st = summary["stress"]
        heading("What the decisions are")
        table((70, 20, 92), ["Decision", "Orders", "What it means on the floor"], [
            ["Pack early", summary["shipEarly"], "Packed before the requested ship day so the transit still lands by Christmas Eve"],
            ["Re-promise", summary["repromise"], "Promised after Christmas, but the plan gets them there in time: tell the store"],
            ["Chase inbound", summary["toChase"], f"Of {summary['receiptsChecked']} deliveries Christmas baskets need, these cost orders if late"],
            ["Still miss Christmas", summary["misses"], "Cannot be on the shelf by Christmas Eve with any decision in this plan"],
        ], align=("LEFT", "RIGHT", "LEFT"))
        heading("Stress tests (with today's decisions)")
        table((122, 60), ["If ...", "Christmas orders still in time"], [
            ["every supplier is as late as it has ever been", f"{st['suppliersAtWorst']} of {summary['christmasOrders']}"],
            [f"the {st['dampLots']} lots in zones forecast too damp are lost", f"{st['dampLotsLost']} of {summary['christmasOrders']}"],
            ["both at once", f"{st['both']} of {summary['christmasOrders']}"],
        ], align=("LEFT", "RIGHT"))
        heading("Baskets per pack day against capacity")
        chart = [d for d in plan["days"] if d["day"] >= fromDay][:21]
        if not chart:
            note("No pack days from this date in the plan.")
            return
        top = max([summary["capacity"]] + [d["baskets"] for d in chart])
        x0, ch = pdf.l_margin + 10, 42
        if pdf.get_y() + ch + 16 > pdf.h - 16:
            pdf.add_page()
        y0 = pdf.get_y() + 2
        bw = (W - 12) / len(chart)
        pdf.set_font(NARROW, size=6.5)
        for i, d in enumerate(chart):
            x = x0 + i * bw
            h_all = ch * d["baskets"] / top
            h_x = ch * d["christmasBaskets"] / top
            pdf.set_fill_color(190, 190, 186)
            pdf.rect(x + 0.6, y0 + ch - h_all, bw - 1.2, h_all, style="F")
            pdf.set_fill_color(*GOOD)
            pdf.rect(x + 0.6, y0 + ch - h_x, bw - 1.2, h_x, style="F")
            pdf.set_text_color(*MUTED)
            pdf.set_xy(x, y0 + ch + 0.8)
            pdf.cell(bw, 3, D(d["day"]).strftime("%d"), align="C")
            pdf.set_xy(x, y0 + ch + 3.6)
            pdf.cell(bw, 3, D(d["day"]).strftime("%b") if i == 0 or d["day"][8:] == "01" else "", align="C")
        cy = y0 + ch - ch * summary["capacity"] / top
        pdf.set_draw_color(*BAD)
        pdf.set_line_width(0.3)
        pdf.dashed_line(x0, cy, x0 + bw * len(chart), cy, 1.2, 0.8)
        pdf.set_line_width(0.2)
        pdf.set_xy(pdf.l_margin - 4, cy - 1.5)
        pdf.set_text_color(*BAD)
        pdf.cell(13, 3, str(summary["capacity"]), align="R")
        pdf.set_y(y0 + ch + 9)
        note("Green: baskets for orders wanted by Christmas Eve. Grey: all baskets. Dashed line: daily packing capacity. "
             "Closed on 25 Dec and 1 Jan.")

    def decisions():
        pdf.add_page()
        title("Decisions to work through", "Each is an Issue in Supply Chain Orchestrator. Accept or close it there; "
              "the plan runs again and these lists follow.")
        groups = [("PLAN-SHIPEARLY-", "Pack early"), ("PLAN-REPROMISE-", "Re-promise"), ("PLAN-CHASE-", "Chase inbound")]
        for prefix, label in groups:
            items = [x for x in plan["decisions"] if x["uid"].startswith(prefix)]
            heading(f"{label} ({len(items)})", room=40 if items else 14)
            if not items:
                note("Nothing to do: the plan does not call for any.")
                continue
            table((8, 16, 158), ["", "Status", "Decision"],
                  [[BOX if x["status"] == "open" else "☑" if BOX != "[ ]" else "[x]", x["status"], x["description"]]
                   for x in items], align=("CENTER", "LEFT", "LEFT"))

    def humidity():
        h = json.loads(iris.cls("TwelveDays.Humidity.Report").Build("LOC-WARE-001"))
        pdf.add_page()
        title("Damp zones", f"Forecast source: {h.get('source', '-')}, {h.get('from', '')} to {h.get('to', '')}. "
              f"{h.get('rule', '')}")
        risky = [z for z in h.get("zones", []) if z.get("lotsAtRisk")]
        table((34, 22, 66, 60), ["Zone", "Peak", "Above a part's limit", "Lots at risk"],
              [[z["name"], f"{z['peakHumidity']}%", (f"{z['riskFrom']} to {z['riskTo']}" if z.get("riskFrom") else "-"),
                f"{len(z.get('lotsAtRisk') or [])} lots"] for z in h.get("zones", [])], align=("LEFT", "RIGHT", "LEFT", "LEFT"))
        for z in risky:
            heading(f"{z['name']}: move or pack first")
            table((8, 52, 40, 22, 22, 38), ["", "Part", "Lot", "Units", "Expires", "Above limit from"],
                  [[BOX, l["name"], l["lotNumber"], qty(int(l["quantity"])), fmt(l["expires"]), l.get("aboveLimitFrom") or "-"]
                   for l in z["lotsAtRisk"]], align=("CENTER", "LEFT", "LEFT", "RIGHT", "LEFT", "LEFT"))

    def day_sheets():
        if not pack_days:
            pdf.add_page()
            title("Pack days")
            note("No pack days from this date in the plan.")
            return
        for d in pack_days:
            day = json.loads(report.Day(d["day"]))
            pdf.add_page()
            title(f"Pack day {D(day['day']):%A %d %B}",
                  f"{day['baskets']} baskets to pack (capacity {day['capacity']}), {day['christmasBaskets']} of them for "
                  f"orders wanted by Christmas Eve. Parts come from the lots that expire first and still have more than "
                  f"21 days left on this day.")
            heading(f"Receive ({len(day['receive'])})")
            if day["receive"]:
                table((8, 30, 40, 24, 54, 26), ["", "Delivery", "Supplier", "Due", "Part", "Units used"],
                      [[BOX, f"{'Shipment' if r['kind'] == 'SupplyShipment' else 'PO'} {r['receiptId'][:8]}", r["supplier"],
                        fmt(r["due"]), r["part"], qty(r["quantity"])] for r in day["receive"]],
                      align=("CENTER", "LEFT", "LEFT", "LEFT", "LEFT", "RIGHT"))
            else:
                note("Nothing from inbound deliveries today: every part comes from stock.")
            heading(f"Pick ({len(day['pick'])} lots)")
            table((8, 20, 58, 46, 24, 26), ["", "Zone", "Part", "Lot", "Expires", "Units"],
                  [[BOX, r["zone"] or "-", r["part"], r["lotNumber"], fmt(r["expires"]), qty(r["quantity"])]
                   for r in day["pick"]], align=("CENTER", "LEFT", "LEFT", "LEFT", "LEFT", "RIGHT"))
            heading(f"Pack ({len(day['pack'])} order lines)")
            table((8, 18, 42, 56, 12, 46), ["", "Order", "Customer", "Basket", "Qty", "On the shelf"],
                  [[BOX, r["salesOrderId"][:8], r["customer"], r["product"], r["baskets"],
                    fmt(r["onShelf"]) + ("  PACK EARLY" if r["shipEarly"] else "  Christmas" if r["wantedByChristmas"] else "")]
                   for r in day["pack"]],
                  align=("CENTER", "LEFT", "LEFT", "LEFT", "RIGHT", "LEFT"))

    run = {"scoreboard": scoreboard, "decisions": decisions, "humidity": humidity, "days": day_sheets}
    for name in sections.split(","):
        run[name]()
    return bytes(pdf.output())
}

}
