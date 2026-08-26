//+------------------------------------------------------------------+
//|                                                   Calendar.mq5   |
//|                     Economic Calendar → FastAPI                  |
//+------------------------------------------------------------------+
#property copyright "Copyright 2025, MetaQuotes Ltd."
#property version   "1.00"

//-------------------------------------------------------------------
// Configuration
//-------------------------------------------------------------------
string calendar_url = "http://127.0.0.1:5000/calendar";

int TIMER_SECONDS = 5;

// Used by CalendarValueLast()
ulong calendar_change_id = 0;
input datetime START_DATE = D'2026.05.01 00:00';
//+------------------------------------------------------------------+
//| Convert calendar value                                           |
//+------------------------------------------------------------------+
double CalendarValueToDouble(long value)
{
   // MQL5 uses LONG_MIN when a value is not available
   if(value == LONG_MIN)
      return 0.0;

   return (double)value / 1000000.0;
}


//+------------------------------------------------------------------+
//| Escape string for JSON                                           |
//+------------------------------------------------------------------+
string JsonEscape(string text)
{
   StringReplace(text, "\\", "\\\\");
   StringReplace(text, "\"", "\\\"");
   StringReplace(text, "\r", "\\r");
   StringReplace(text, "\n", "\\n");
   StringReplace(text, "\t", "\\t");

   return text;
}


//+------------------------------------------------------------------+
//| Create JSON object for one calendar event                        |
//+------------------------------------------------------------------+
string MakeCalendarJSON(
   long event_time,
   long eventID,
   string country,
   string event_name,
   double actualval,
   double preval,
   double forecastval,
   int importance
)
{
   return StringFormat(
      "{\"event_time\":%lld,"
      "\"eventid\":%lld,"
      "\"country\":\"%s\","
      "\"event\":\"%s\","
      "\"actualval\":%.2f,"
      "\"preval\":%.2f,"
      "\"forecastval\":%.2f,"
      "\"importance\":%d}",

      event_time,
      eventID,
      JsonEscape(country),
      JsonEscape(event_name),
      actualval,
      preval,
      forecastval,
      importance
   );
}


//+------------------------------------------------------------------+
//| Send calendar JSON to FastAPI                                    |
//+------------------------------------------------------------------+
bool SendingCalendarData(
   string url,
   string data
)
{
   string headers =
      "Content-Type: application/json\r\n";

   char result[];
   char postData[];
   string response;

   int dataSize = StringToCharArray(
      data,
      postData,
      0,
      WHOLE_ARRAY,
      CP_UTF8
   );

   // Remove NULL terminator
   if(dataSize > 0)
      ArrayResize(postData, dataSize - 1);

   ResetLastError();

   int res = WebRequest(
      "POST",
      url,
      headers,
      5000,
      postData,
      result,
      response
   );

   Print("WebRequest HTTP result: ", res);

   if(res == 200)
   {
      Print("Calendar data sent successfully");
      return true;
   }

   Print(
      "WebRequest failed. ",
      "HTTP code: ", res,
      " | Error: ", GetLastError(),
      " | Response: ", response
   );

   return false;
}


//+------------------------------------------------------------------+
//| Convert MqlCalendarValue[] to JSON                               |
//+------------------------------------------------------------------+
string BuildCalendarJSON(
   MqlCalendarValue &values[],
   int count
)
{
   string jsonData = "[";
   bool first = true;

   int processed = 0;

   for(int i = 0; i < count; i++)
   {
      MqlCalendarEvent event;
      MqlCalendarCountry country;

      //--------------------------------------------------------------
      // Get event information
      //--------------------------------------------------------------
      ResetLastError();

      if(!CalendarEventById(
         values[i].event_id,
         event
      ))
      {
         Print(
            "CalendarEventById failed. ",
            "Event ID: ",
            values[i].event_id,
            " | Error: ",
            GetLastError()
         );

         continue;
      }

      //--------------------------------------------------------------
      // Get country information
      //--------------------------------------------------------------
      ResetLastError();

      if(!CalendarCountryById(
         event.country_id,
         country
      ))
      {
         Print(
            "CalendarCountryById failed. ",
            "Country ID: ",
            event.country_id,
            " | Error: ",
            GetLastError()
         );

         continue;
      }

      //--------------------------------------------------------------
      // Get actual / forecast / previous
      //--------------------------------------------------------------
      double forecast =
         CalendarValueToDouble(
            values[i].forecast_value
         );

      double actual =
         CalendarValueToDouble(
            values[i].actual_value
         );

      double previous =
         CalendarValueToDouble(
            values[i].prev_value
         );

      //--------------------------------------------------------------
      // Convert event time to milliseconds
      //--------------------------------------------------------------
      long event_time_ms =
         (long)values[i].time * 1000;

      //--------------------------------------------------------------
      // Country code
      //--------------------------------------------------------------
      string country_code = country.code;

      //--------------------------------------------------------------
      // Create JSON object
      //--------------------------------------------------------------
      string data = MakeCalendarJSON(
         event_time_ms,
         values[i].event_id,
         country_code,
         event.name,
         actual,
         previous,
         forecast,
         event.importance
      );

      //--------------------------------------------------------------
      // Add comma between objects
      //--------------------------------------------------------------
      if(!first)
         jsonData += ",";

      jsonData += data;

      first = false;
      processed++;

      //--------------------------------------------------------------
      // Debug
      //--------------------------------------------------------------
      Print(
         "Calendar Event: ",event.name," | Country: ",country_code," | Importance: ",event.importance," | Time: ",
         TimeToString(
            values[i].time,
            TIME_DATE | TIME_SECONDS
         )
      );
   }

   jsonData += "]";

   Print(
      "Calendar records: ",
      count,
      " | Successfully processed: ",
      processed
   );

   return jsonData;
}


//+------------------------------------------------------------------+
//| Initial calendar synchronization                                 |
//+------------------------------------------------------------------+
bool InitialCalendarSync()
{
   Print("========================================");
   Print("Starting initial calendar synchronization");
   Print("========================================");

   MqlCalendarValue values[];

   datetime from = START_DATE;
   datetime to = TimeCurrent();

   Print("From: ",TimeToString(from,TIME_DATE | TIME_SECONDS));
   Print("To: ",TimeToString(to,TIME_DATE | TIME_SECONDS));

   //---------------------------------------------------------------
   // Get historical calendar values
   //---------------------------------------------------------------
   ResetLastError();

   int count = CalendarValueHistory(values,from,to);

   if(count < 0)
   {
      Print("CalendarValueHistory failed. ","Error: ",GetLastError());
      return false;
   }

   Print("Initial calendar events found: ",count);

   //---------------------------------------------------------------
   // No data
   //---------------------------------------------------------------
   if(count == 0)
   {
      Print("No calendar events found during initial synchronization.");
      return true;
   }

   //---------------------------------------------------------------
   // Build JSON
   //---------------------------------------------------------------
   string jsonData =
      BuildCalendarJSON(
         values,
         count
      );

   //---------------------------------------------------------------
   // Send to FastAPI
   //---------------------------------------------------------------
   if(jsonData == "[]")
   {
      Print("No valid calendar events to send.");
   }
   else
   {
      SendingCalendarData(calendar_url,jsonData);
   }

   return true;
}


//+------------------------------------------------------------------+
//| Check calendar updates                                           |
//+------------------------------------------------------------------+
void CheckCalendarUpdates()
{
   MqlCalendarValue values[];

   ResetLastError();
   int count = CalendarValueLast(calendar_change_id,values);

   if(count < 0)
   {
      Print(
         "CalendarValueLast failed. ",
         "Error: ",
         GetLastError()
      );

      return;
   }

   
   // Nothing changed
   if(count == 0)
   {
      return;
   }

  
   // Changes detected
   Print("Calendar update detected: ",count," value(s)");
   Print("Change ID: ",calendar_change_id);

   
   // Build JSON
   string jsonData =
      BuildCalendarJSON(
         values,
         count
      );

   // Send only if there is data
   if(jsonData == "[]")
   {
      Print("CalendarValueLast returned updates, ","but no valid events could be processed." );
   }
   else
   {
      SendingCalendarData(
         calendar_url,
         jsonData
      );
   }
}


//+------------------------------------------------------------------+
//| Expert initialization                                            |
//+------------------------------------------------------------------+
int OnInit()
{
   Print("========================================");
   Print("Economic Calendar EA");
   Print("Starting...");
   Print("========================================");

   //---------------------------------------------------------------
   // Start timer
   //---------------------------------------------------------------
   if(!EventSetTimer(TIMER_SECONDS))
   {
      Print(
         "Failed to create timer. Error: ",
         GetLastError()
      );

      return INIT_FAILED;
   }

   Print("Timer started: every ",TIMER_SECONDS, " seconds");

   //---------------------------------------------------------------
   // Initial synchronization
   //---------------------------------------------------------------
   if(!InitialCalendarSync())
   {
      Print(
         "Initial calendar synchronization failed."
      );
   }

   return INIT_SUCCEEDED;
}


//+------------------------------------------------------------------+
//| Expert deinitialization                                          |
//+------------------------------------------------------------------+
void OnDeinit(
   const int reason
)
{
   EventKillTimer();

}


//+------------------------------------------------------------------+
//| Timer                                                            |
//+------------------------------------------------------------------+
void OnTimer()
{
   CheckCalendarUpdates();
}

