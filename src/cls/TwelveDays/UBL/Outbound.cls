/// Ship notices from the warehouse to the stores, as OASIS UBL 2.1 DespatchAdvice documents.
///
/// <p>A notice is built from the packing plan with today's decisions: the CrunchCo warehouse despatches, the
/// store receives, the SCO sales order is the order reference, and each order line is a despatch line with its
/// baskets, the basket's item id, and the lots its parts are picked from (first expiring first), each with its
/// lot number and expiry date. The shipment carries the day the order is packed and despatched and the day it
/// is on the store's shelf.</p>
///
/// <p>After every plan, <method>SendDayOne</method> sends the notices of the orders that leave on the plan's first
/// day through SCO's production (TwelveDays.UBL.DocumentService to TwelveDays.UBL.StoreNoticeOperation, which
/// writes each one to the out folder), so each shows in Visual Trace. A notice whose content has not changed
/// since it was last sent is not sent again. GET /ubl/despatch-advice/{order} builds one for any planned order.</p>
Class TwelveDays.UBL.Outbound
{

/// The warehouse the notices are sent from.
Parameter WAREHOUSE = "LOC-WARE-001";

/// The production item that takes documents in, for both directions.
Parameter SERVICE = "TwelveDays.UBL.DocumentService";

/// The DespatchAdvice for one planned sales order, as {"xml", "docId", "customerId", "packDay", "onShelf"}
/// in JSON, or "" when the order is not in the plan or not fully planned.
ClassMethod DespatchAdvice(salesOrderId As %String) As %String [ Language = python ]
{
    import iris, json
    from datetime import date, timedelta
    import xml.etree.ElementTree as ET

    lookup = iris.cls("TwelveDays.Util.Lookup")
    q = lambda sql, *a: list(iris.sql.exec(sql, *a))

    def day(v):
        if v in (None, ""):
            return None
        text = str(v)
        return date(1840, 12, 31) + timedelta(days=int(text)) if text.isdigit() else date.fromisoformat(text[:10])

    def num(v):
        v = float(v)
        return str(int(v)) if v == int(v) else f"{v:.4f}".rstrip("0")

    found = q("SELECT %EXACT(customerId), decidedPackDay, decidedOnShelf, requestedDelivery, committedDelivery "
              "FROM TwelveDays_Data.PlanOrder WHERE salesOrderId = ?", salesOrderId)
    if not found or found[0][1] in (None, ""):
        return ""
    customer, pack, on, wanted, promised = found[0]
    pack, on, wanted, promised = day(pack), day(on), day(wanted), day(promised)
    order = q("SELECT orderPlacedDate, %EXACT(shipToLocationId) FROM SC_Data.SalesOrder WHERE uid = ?", salesOrderId)
    placed, ship_to = order[0] if order else (None, None)
    if not ship_to:
        loc = q("SELECT %EXACT(primaryLocationId) FROM SC_Data.Customer WHERE uid = ?", customer)
        ship_to = loc[0][0] if loc else None

    shipped = {}
    for line, n in q("SELECT %EXACT(s.salesOrderLineId), SUM(s.quantityShipped) FROM SC_Data.SalesShipmentLine s "
                     "JOIN SC_Data.SalesOrderLine l ON l.uid = s.salesOrderLineId WHERE l.salesOrderId = ? "
                     "GROUP BY s.salesOrderLineId", salesOrderId):
        shipped[line] = float(n or 0)
    lines = []
    for uid, number, product, qty in q("SELECT %EXACT(uid), lineNumber, %EXACT(productId), quantity FROM SC_Data.SalesOrderLine "
                                       "WHERE salesOrderId = ? ORDER BY lineNumber", salesOrderId):
        left = float(qty) - shipped.get(uid, 0.0)
        if left > 0:
            lines.append({"uid": uid, "number": str(number), "product": product, "qty": left, "picks": []})
    for line, part, source, kind, n in q("SELECT %EXACT(salesOrderLineId), %EXACT(partId), %EXACT(source), sourceKind, quantity "
                                         "FROM TwelveDays_Data.PlanLot WHERE salesOrderId = ? ORDER BY partId, source", salesOrderId):
        for l in lines:
            if l["uid"] == line:
                pick = {"part": part, "kind": kind, "source": source, "qty": float(n)}
                if kind == "Lot":
                    lot = q("SELECT lotNumber, expirationDate FROM SC_Data.ProductInventory WHERE uid = ?", source)
                    pick["lot"], pick["expires"] = (lot[0][0], day(lot[0][1])) if lot else (source, None)
                l["picks"].append(pick)
    if not lines:
        return ""

    NS = {"": "urn:oasis:names:specification:ubl:schema:xsd:DespatchAdvice-2",
          "cac": "urn:oasis:names:specification:ubl:schema:xsd:CommonAggregateComponents-2",
          "cbc": "urn:oasis:names:specification:ubl:schema:xsd:CommonBasicComponents-2"}
    for prefix, uri in NS.items():
        ET.register_namespace(prefix, uri)

    def el(parent, name, text=None, **attrs):
        prefix, _, local = name.rpartition(":")
        e = ET.SubElement(parent, f"{{{NS[prefix]}}}{local}", attrs)
        if text is not None:
            e.text = str(text)
        return e

    def party(parent, role, uid, name, location):
        p = el(el(parent, f"cac:{role}"), "cac:Party")
        el(el(p, "cac:PartyIdentification"), "cbc:ID", uid)
        el(el(p, "cac:PartyName"), "cbc:Name", name)
        address(p, "cac:PostalAddress", location)

    def address(parent, name, location):
        row = q("SELECT street, city, postalCode, stateProvince, country FROM SC_Data.Location WHERE uid = ?", location or "")
        if not row:
            return
        street, city, postal, state, country = row[0]
        a = el(parent, name)
        if street: el(a, "cbc:StreetName", street)
        if city: el(a, "cbc:CityName", city)
        if postal: el(a, "cbc:PostalZone", postal)
        if state: el(a, "cbc:CountrySubentity", state)
        el(el(a, "cac:Country"), "cbc:IdentificationCode", "US" if (country or "USA") in ("USA", "US") else country)

    warehouse = iris.cls("TwelveDays.UBL.Outbound")._GetParameter("WAREHOUSE")
    today = iris.cls("TwelveDays.Util.Dates")._GetParameter("ASOF")
    doc_id = f"TD-ASN-{salesOrderId[:8].upper()}-{pack:%Y%m%d}"
    store = lookup.CustomerName(customer)

    # Elements in the order the UBL 2.1 DespatchAdvice schema lists them.
    root = ET.Element(f"{{{NS['']}}}DespatchAdvice")
    el(root, "cbc:UBLVersionID", "2.1")
    el(root, "cbc:ID", doc_id)
    el(root, "cbc:IssueDate", today)
    el(root, "cbc:Note", f"Order {salesOrderId[:8]} for {store}: packed and despatched {pack:%a} {pack.day} {pack:%b}, "
                         f"on the shelf {on:%a} {on.day} {on:%b}, from the Twelve Days packing plan.")
    el(root, "cbc:LineCountNumeric", len(lines))
    ref = el(root, "cac:OrderReference")
    el(ref, "cbc:ID", salesOrderId)
    if placed:
        el(ref, "cbc:IssueDate", day(placed).isoformat())
    wrow = q("SELECT name FROM SC_Data.Location WHERE uid = ?", warehouse)
    party(root, "DespatchSupplierParty", warehouse, wrow[0][0] if wrow and wrow[0][0] else "CrunchCo", warehouse)
    party(root, "DeliveryCustomerParty", customer, store, ship_to)
    shipment = el(root, "cac:Shipment")
    el(shipment, "cbc:ID", f"TD-SHIP-{salesOrderId[:8].upper()}")
    el(shipment, "cbc:TotalGoodsItemQuantity", int(sum(l["qty"] for l in lines)))
    delivery = el(shipment, "cac:Delivery")
    address(delivery, "cac:DeliveryAddress", ship_to)
    if wanted:
        el(el(delivery, "cac:RequestedDeliveryPeriod"), "cbc:EndDate", wanted.isoformat())
    if promised:
        el(el(delivery, "cac:PromisedDeliveryPeriod"), "cbc:EndDate", promised.isoformat())
    el(el(delivery, "cac:EstimatedDeliveryPeriod"), "cbc:EndDate", on.isoformat())
    el(el(delivery, "cac:Despatch"), "cbc:EstimatedDespatchDate", pack.isoformat())

    for i, l in enumerate(lines, 1):
        line = el(root, "cac:DespatchLine")
        el(line, "cbc:ID", i)
        el(line, "cbc:DeliveredQuantity", num(l["qty"]), unitCode="EA")
        olr = el(line, "cac:OrderLineReference")
        el(olr, "cbc:LineID", l["number"])
        el(olr, "cbc:SalesOrderLineID", l["uid"])
        el(el(olr, "cac:OrderReference"), "cbc:ID", salesOrderId)
        item = el(line, "cac:Item")
        el(item, "cbc:Name", lookup.ProductName(l["product"]))
        el(el(item, "cac:SellersItemIdentification"), "cbc:ID", l["product"])
        # One item instance per lot (or inbound delivery) the basket's parts are picked from.
        for p in l["picks"]:
            inst = el(item, "cac:ItemInstance")
            prop = el(inst, "cac:AdditionalItemProperty")
            el(prop, "cbc:Name", "Part")
            el(prop, "cbc:Value", f"{p['part']} {lookup.ProductName(p['part'])}")
            el(prop, "cbc:ValueQuantity", num(p["qty"]), unitCode="EA")
            if p["kind"] == "Lot":
                lot = el(inst, "cac:LotIdentification")
                el(lot, "cbc:LotNumberID", p["lot"])
                if p["expires"]:
                    el(lot, "cbc:ExpiryDate", p["expires"].isoformat())
            else:
                prop = el(inst, "cac:AdditionalItemProperty")
                el(prop, "cbc:Name", "Received from")
                el(prop, "cbc:Value", f"{p['kind']} {p['source']}")

    ET.indent(root)
    xml = '<?xml version="1.0" encoding="UTF-8"?>\n' + ET.tostring(root, encoding="unicode") + "\n"
    return json.dumps({"xml": xml, "docId": doc_id, "customerId": customer, "packDay": pack.isoformat(), "onShelf": on.isoformat()})
}

/// Sends the notices of the orders despatched on the plan's first day through the production, each one whose
/// content changed since it was last sent (or never sent). Run as its own process after every plan; does
/// nothing while the production is stopped (as during the image build). Returns how many it sent.
ClassMethod SendDayOne() As %Integer
{
    set sent = 0
    try {
        quit:'##class(Ens.Director).IsProductionRunning()
        // Read a whole plan, not one being rewritten.
        quit:'##class(TwelveDays.Plan.Packing).BeginRead(120)
        try {
            set orders = [].%FromJSON(..DayOneOrders())
        } catch ex {
            do ##class(TwelveDays.Plan.Packing).EndRead()
            throw ex
        }
        do ##class(TwelveDays.Plan.Packing).EndRead()
        // One notice at a time, so a second run started by a quick re-plan does not send the same one twice.
        lock +^TwelveDays.UBL("send"):300
        quit:'$test
        try {
            set iter = orders.%GetIterator()
            while iter.%GetNext(, .oid) {
                set sent = sent + ..Send(oid)
            }
        } catch ex {
            lock -^TwelveDays.UBL("send")
            throw ex
        }
        lock -^TwelveDays.UBL("send")
    } catch ex {
        do ##class(%SYS.System).WriteToConsoleLog("Twelve Days: ship notices not sent: "_ex.DisplayString(), 0, 1)
    }
    return sent
}

/// The sales orders the plan with today's decisions has despatched on its first pack day, as a JSON list.
ClassMethod DayOneOrders() As %String [ Language = python ]
{
    import iris, json
    first = list(iris.sql.exec("SELECT MIN(packDay) FROM TwelveDays_Data.PlanDay"))[0][0]
    if first in (None, ""):
        return "[]"
    return json.dumps([str(o) for (o,) in iris.sql.exec(
        "SELECT %EXACT(salesOrderId) FROM TwelveDays_Data.PlanOrder WHERE decidedPackDay = ? ORDER BY salesOrderId", first)])
}

/// Sends one order's notice unless the last one sent for it was the same. Returns 1 if it was sent.
ClassMethod Send(salesOrderId As %String) As %Boolean
{
    set json = ..DespatchAdvice(salesOrderId)
    return:json="" 0
    set notice = {}.%FromJSON(json)
    set key = $system.Encryption.Base64Encode($system.Encryption.SHA1Hash($zconvert(notice.xml, "O", "UTF8")))
    set last = ""
    &sql(SELECT TOP 1 contentKey INTO :last FROM TwelveDays_Data.UBLMessage WHERE direction = 'out' AND orderId = :salesOrderId ORDER BY ID DESC)
    return:(SQLCODE=0)&&(last=key) 0
    set msg = ##class(TwelveDays.Data.UBLMessage).%New()
    set msg.direction = "out", msg.docType = "DespatchAdvice", msg.docId = notice.docId, msg.partyId = notice.customerId
    set msg.orderId = salesOrderId, msg.status = "queued", msg.contentKey = key
    set msg.note = "Despatched "_notice.packDay_", on the shelf "_notice.onShelf
    do msg.xml.Write(notice.xml)
    $$$ThrowOnError(msg.%Save())
    set doc = ##class(TwelveDays.UBL.Document).%New()
    set doc.messageId = msg.%Id(), doc.direction = "out", doc.docType = msg.docType, doc.docId = msg.docId
    set doc.orderId = salesOrderId, doc.partyId = msg.partyId
    do doc.xml.CopyFrom(msg.xml)
    $$$ThrowOnError(##class(Ens.Director).CreateBusinessService(..#SERVICE, .service))
    $$$ThrowOnError(service.ProcessInput(doc, .out))
    return 1
}

}
