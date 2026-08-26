from flask import Flask, request
import psycopg2
from psycopg2.extras import execute_values
import threading

app = Flask(__name__)

conn = psycopg2.connect(
    host="localhost",
    dbname="fxdata",
    user="postgres",
    password="password"
)

with conn.cursor() as cur:
    cur.execute("""
        CREATE TABLE IF NOT EXISTS mt_calendar(
            event_time  bigint not null, 
            event_id    varchar(64) not null,
            country     varchar(10)  not null,
            event_name varchar(128) not null,
            actual_val DOUBLE PRECISION,
            prev_val   DOUBLE PRECISION,
            forecast_val DOUBLE PRECISION,
            importance SMALLINT,

            CONSTRAINT mt_calendar_pkey PRIMARY KEY (event_time, event_id)
        )
    """)
conn.commit()

buffer = []
lock = threading.Lock()

BATCH_SIZE = 1000

@app.route('/calendar', methods=['POST'])
def calendar():
    data = request.get_json(force=True, silent=True)

    if not isinstance(data, list):
        print(f"[ERROR] Bad payload: {request.data[:500]}")
        return f"expected JSON array, got: {request.data[:200]}", 400

    with lock:
        buffer.extend(data)

        if len(buffer) >= BATCH_SIZE:
            flush()

    return "ok"

FIELD_ALIASES = {
    'event_time': ('event_time',),
    'event_id':('event_id', 'eventid'),
    'country':  ('country',),
    'event_name': ('event_name', 'event'),
    'actual_val': ('actual_val', 'actualval'),
    'prev_val': ('prev_val', 'preval'),
    'forecast_val':('forecast_val', 'forecastval'),
    'importance': ('importance',),
}

def _normalize(d):
    row = {}
    for col, aliases in FIELD_ALIASES.items():
        for alias in aliases:
            if alias in d:
                row[col] = d[alias]
                break
    return row

def flush():
    global buffer
    if not buffer:
        return

    valid = []
    for d in buffer:
        row = _normalize(d)
        missing = [col for col in FIELD_ALIASES if col not in row]
        if missing:
            print(f"[ERROR] dropping malformed record (missing {missing}): {d}")
        else:
            valid.append(row)

    buffer = []

    if not valid:
        return

    try:
        with conn.cursor() as cur:
            execute_values(cur, """
                INSERT INTO mt_calendar (event_time,event_id,country,event_name,actual_val,prev_val,forecast_val,importance)
                VALUES %s
                ON CONFLICT DO NOTHING
            """, [
                (d['event_time'], d['event_id'], d['country'], d['event_name'], d['actual_val'],d['prev_val'],d['forecast_val'],d['importance'])
                for d in valid
            ])
        conn.commit()
    except Exception as e:
        conn.rollback()
        print(f"[ERROR] flush failed: {e}")

# background flush every few seconds
def auto_flush():
    import time
    while True:
        time.sleep(5)
        try:
            with lock:
                flush()
        except Exception as e:
            print(f"[ERROR] auto_flush: {e}")

threading.Thread(target=auto_flush, daemon=True).start()

app.run(host="0.0.0.0", port=5000, debug=True)

