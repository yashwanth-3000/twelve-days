/// The packing plan on paper, for the warehouse floor: a PDF put together from sections the reader
/// picks and orders (Community Idea DPI-I-282, "organize widgets on a list, then print this view
/// in a PDF file"). The sections are the plan's own parts and the widgets of the IRIS BI dashboard,
/// in any mix and order.
///
/// <ul>
/// <li><b>scoreboard</b>: Christmas orders on the shelf as promised, as the orders stand and with
/// today's decisions; the stress tests; baskets per day against the packing capacity.</li>
/// <li><b>decisions</b>: the plan's SCO Issues with the status Sam gave them, to tick off.</li>
/// <li><b>humidity</b>: warehouse zones the forecast takes above a part's limit, and the lots there.</li>
/// <li><b>days</b>: one sheet per pack day: deliveries to receive, lots to pick by zone, baskets to
/// pack per order, each with a box to tick.</li>
/// <li><b>widget:</b><i>name</i>: a widget of the IRIS BI dashboard (DASHBOARD), such as
/// widget:supplierOnTime. IRIS BI runs the widget's pivot when the PDF is made, and the sheet prints
/// its title, its numbers and, for a bar chart, the bars.</li>
/// </ul>
/// The plan's parts come from the same data as GET /plan and GET /plan/day/{day}.
Class TwelveDays.Plan.Sheet
{

Parameter SECTIONS = "scoreboard,decisions,humidity,days";

/// The dashboard whose widgets can be printed.
Parameter DASHBOARD = "Twelve Days/Holiday Rush.dashboard";

/// Most rows of a widget printed; a pivot with more is cut, and the sheet says so.
Parameter WIDGETROWS = 40;

/// The dashboard's widgets that show a pivot, in dashboard order, as JSON:
/// [{"name", "title", "pivot", "chart"}]. chart is the widget's display: pivot (a table), barChart, ...
ClassMethod Widgets() As %String
{
    set out = []
    set dashboard = ##class(%DeepSee.UserLibrary.Utils).%OpenFolderItem(..#DASHBOARD, .sc)
    return:'$isobject(dashboard) out.%ToJSON()
    for i = 1:1:dashboard.widgets.Count() {
        set w = dashboard.widgets.GetAt(i)
        continue:(w.type '= "pivot")||(w.dataSource = "")
        do out.%Push({"name": (w.name), "title": (w.title), "pivot": ($piece(w.dataSource, ".pivot")), "chart": (w.subtype)})
    }
    return out.%ToJSON()
}

/// Runs the pivot of dashboard widget <var>name</var> (any case) in IRIS BI and returns what it shows,
/// as JSON: {"name", "title", "pivot", "chart", "mdx", "columns": [label], "rows": [{"label", "values"}],
/// "colours": [hex], "more"}. An empty cell is null; a column's colour is the one the dashboard's colour lists
/// give it ("" for none); more is the number of rows past WIDGETROWS left out.
ClassMethod Widget(name As %String) As %String
{
    set found = ""
    set widgets = [].%FromJSON(..Widgets())
    set iter = widgets.%GetIterator()
    while iter.%GetNext(, .w) {
        if $zconvert(w.name, "L") = $zconvert(name, "L") set found = w quit
    }
    if found = "" throw ##class(%Exception.General).%New("NoWidget", , , "no widget "_name_" on "_..#DASHBOARD)
    set mdx = ##class(%DeepSee.Utils).%GetMDXFromPivot(found.pivot_".pivot", .sc, 1, , .rs)
    $$$ThrowOnError(sc)
    set found.mdx = mdx, columns = [], rows = [], colours = []
    set ncol = rs.%GetAxisSize(1), nrow = rs.%GetAxisSize(2)
    set lists = $listbuild(##class(TwelveDays.Setup.Dashboards).#PLANCOLOURS, ##class(TwelveDays.Setup.Dashboards).#EXPIRYCOLOURS,
                           ##class(TwelveDays.Setup.Dashboards).#ZONECOLOURS)
    for k = 1:1:$listlength(lists) {
        kill terms
        do ##class(%DeepSee.TermList).%GetValueArray($list(lists, k), .terms)
        merge known = terms
    }
    for c = 1:1:ncol {
        set label = ..Label(rs, 1, c)
        do columns.%Push(label)
        do colours.%Push($select(label = "": "", 1: $get(known(label))))
    }
    for r = 1:1:$select(nrow > ..#WIDGETROWS: ..#WIDGETROWS, 1: nrow) {
        set values = []
        for c = 1:1:ncol {
            set v = rs.%GetOrdinalValue(c, r)
            if v = "" { do values.%Push("", "null") } else { do values.%Push(+v, "number") }
        }
        do rows.%Push({"label": (..Label(rs, 2, r)), "values": (values)})
    }
    set found.columns = columns, found.colours = colours, found.rows = rows, found.more = $select(nrow > ..#WIDGETROWS: nrow - ..#WIDGETROWS, 1: 0)
    return found.%ToJSON()
}

/// The label of one member on an axis; a member nested under another reads "outer / inner".
ClassMethod Label(rs As %DeepSee.ResultSet, axis As %Integer, position As %Integer) As %String [ Private ]
{
    set n = rs.%GetOrdinalLabel(.parts, axis, position), label = ""
    for k = n:-1:1 { set label = label_$select(label = "": "", 1: " / ")_$get(parts(k)) }
    return label
}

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
        groups = [("PLAN-EARLY-", "Pack early"), ("PLAN-REPROMISE-", "Re-promise"), ("PLAN-CHASE-", "Chase inbound")]
        for prefix, label in groups:
            items = [x for x in plan["decisions"] if x["uid"].startswith(prefix)]
            heading(f"{label} ({len(items)})", room=40 if items else 14)
            if not items:
                note("Nothing to do: the plan does not call for any.")
                continue
            # A decision waiting for Sam's answer is in SCO's workflow: still open, not done.
            table((8, 16, 158), ["", "Status", "Decision"],
                  [[BOX if x["status"] != "closed" else "☑" if BOX != "[ ]" else "[x]", "done" if x["status"] == "closed" else "open", x["description"]]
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

    def num(v):
        if v is None:
            return "-"
        return f"{v:,.0f}" if float(v).is_integer() or abs(v) >= 1000 else f"{v:,.1f}"

    def widget(name):
        w = json.loads(iris.cls("TwelveDays.Plan.Sheet").Widget(name))
        cols, rows = w["columns"], w["rows"]
        # A widget begins a page only when the one it would share has too little room left.
        if pdf.page == 0 or pdf.get_y() > pdf.h - pdf.b_margin - 70:
            pdf.add_page()
        else:
            pdf.ln(4)
        pdf.set_font(BODY, "B", 12)
        pdf.set_text_color(*INK)
        pdf.multi_cell(0, 6, w["title"], align="L", new_x="LMARGIN", new_y="NEXT")
        note(f"IRIS BI dashboard widget, pivot {w['pivot']}, run when this PDF was made.")
        bars = w["chart"].startswith("barChart") and rows and len(cols) <= 4
        if bars:
            stacked = "Stacked" in w["chart"] or len(cols) == 1
            totals = [sum(v or 0 for v in r["values"]) if stacked else max([v or 0 for v in r["values"]] + [0]) for r in rows]
            top = max(totals + [1e-9])
            lw, bh, gap = 52, 4.2, 1.6
            bw = W - lw - 22
            # The dashboard's own colour for a column when its colour lists name one, else the same colour-blind safe set.
            spare = [(0, 114, 178), (230, 159, 0), (0, 158, 115), (204, 121, 167)]
            palette = [tuple(int(h[i:i + 2], 16) for i in (1, 3, 5)) if h.startswith("#") else spare[i]
                       for i, h in enumerate(w["colours"])]
            if len(cols) > 1:
                pdf.set_font(NARROW, size=7.5)
                x = pdf.l_margin
                for i, c in enumerate(cols):
                    pdf.set_fill_color(*palette[i])
                    pdf.rect(x, pdf.get_y() + 1, 3, 3, style="F")
                    pdf.set_xy(x + 4, pdf.get_y())
                    pdf.set_text_color(*MUTED)
                    pdf.cell(pdf.get_string_width(c) + 6, 5, c)
                    x = pdf.get_x()
                pdf.ln(6)
            for r, total in zip(rows, totals):
                if pdf.get_y() + bh + gap > pdf.h - pdf.b_margin:
                    pdf.add_page()
                y = pdf.get_y()
                pdf.set_font(NARROW, size=7.5)
                pdf.set_text_color(*INK)
                label = r["label"]
                while pdf.get_string_width(label) > lw - 2 and len(label) > 4:
                    label = label[:-2]
                pdf.cell(lw, bh, label if label == r["label"] else label[:-1] + "…")
                x = pdf.l_margin + lw
                for i, v in enumerate(r["values"]):
                    if not v:
                        continue
                    seg = bw * v / top
                    pdf.set_fill_color(*palette[i % len(palette)])
                    if stacked:
                        pdf.rect(x, y + 0.5, seg, bh - 1, style="F")
                        x += seg
                    else:
                        h = (bh - 1) / len(cols)
                        pdf.rect(x, y + 0.5 + i * h, seg, h, style="F")
                pdf.set_xy(pdf.l_margin + lw + bw * total / top + 1.5, y)
                pdf.set_text_color(*MUTED)
                pdf.cell(20, bh, num(total))
                pdf.set_xy(pdf.l_margin, y + bh + gap)
            pdf.ln(3)
        if not bars or len(cols) > 1:
            label_w = 60 if len(cols) <= 5 else 46
            cw = (W - label_w) / max(len(cols), 1)
            table((label_w,) + (cw,) * len(cols), [""] + cols,
                  [[r["label"]] + [num(v) for v in r["values"]] for r in rows], align=("LEFT",) + ("RIGHT",) * len(cols))
        if w["more"]:
            note(f"{w['more']} more rows not printed; the dashboard shows them all.")

    run = {"scoreboard": scoreboard, "decisions": decisions, "humidity": humidity, "days": day_sheets}
    for name in sections.split(","):
        if name.startswith("widget:"):
            widget(name[len("widget:"):])
        else:
            run[name]()
    return bytes(pdf.output())
}

}
