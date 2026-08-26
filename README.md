# Economic Calendar System

## Overview

The Economic Calendar System retrieves economic calendar data from **MetaTrader 5 (MT5)** using an **MQL5 Expert Advisor (EA)** and sends the data to a **FastAPI backend**.

The system consists of two main components:

1. **MT5 Economic Calendar EA**
   - Retrieves calendar data from MT5.
   - Performs initial synchronization.
   - Detects new and updated calendar data.
   - Sends calendar data to the API using HTTP POST.

2. **FastAPI**
   - Receives calendar data from the EA.
   - Validates and processes the data.
   - Stores or updates calendar events in the database.

---

## Architecture

```text                         MT5 Terminal
                              │
                              ▼
                    MT5 Economic Calendar
                              │
                              ▼
                       MQL5 Calendar EA
                              │
                 ┌────────────┴────────────┐
                 │                         │
                 ▼                         ▼
      CalendarValueHistory()       CalendarValueLast()
       Initial Synchronization       New / Updated Data
                 │                         │
                 └────────────┬────────────┘
                              ▼
                         Build JSON
                              │
                              ▼
                         WebRequest()
                              │
                         HTTP POST
                              │
                              ▼
                      FastAPI /calendar
                              │
                              ▼
                          Validation
                              │
                              ▼
                        Insert / Update
                              │
                              ▼
                           Database