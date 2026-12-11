/// Talks to the weather source. The URL comes from the WEATHER_URL environment variable when set,
/// otherwise from the BaseURL setting. Twelve Days ships with a replay service (weather-replay)
/// so it works offline; point WEATHER_URL at https://api.open-meteo.com/v1/forecast for live data.
Class TwelveDays.Weather.ForecastOperation Extends Ens.BusinessOperation
{

Property BaseURL As %String(MAXLEN = 300) [ InitialExpression = "http://weather:8080/v1/forecast" ];

Parameter SETTINGS = "BaseURL:Basic";

Parameter INVOCATION = "Queue";

Method Fetch(request As TwelveDays.Weather.FetchRequest, Output response As TwelveDays.Weather.FetchResponse) As %Status
{
    set response = ##class(TwelveDays.Weather.FetchResponse).%New()
    set result = ..Download(..BaseURL, request.latitude, request.longitude)
    set response.source = $piece(result, $char(1), 1)
    do response.forecast.Write($piece(result, $char(1), 2, *))
    return $$$OK
}

/// Returns "source" _ $char(1) _ "json".
ClassMethod Download(baseURL As %String, latitude As %Numeric, longitude As %Numeric) As %String [ Language = python ]
{
    import json, os, urllib.parse, urllib.request

    url = os.environ.get("WEATHER_URL") or baseURL
    query = urllib.parse.urlencode({
        "latitude": latitude, "longitude": longitude,
        "hourly": "temperature_2m,relative_humidity_2m,dew_point_2m,precipitation",
        "past_days": 1, "forecast_days": 7, "timezone": "America/New_York",
    })
    with urllib.request.urlopen(f"{url}?{query}", timeout=20) as resp:
        body = json.load(resp)
    source = body.get("source") or f"Open-Meteo forecast ({urllib.parse.urlparse(url).netloc})"
    return source + chr(1) + json.dumps(body)
}

XData MessageMap
{
<MapItems>
  <MapItem MessageType="TwelveDays.Weather.FetchRequest">
    <Method>Fetch</Method>
  </MapItem>
</MapItems>
}

}
