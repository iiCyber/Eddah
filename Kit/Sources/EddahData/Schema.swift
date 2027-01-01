import Foundation
import GRDB

/// The tables. A released migration is never edited: every change is a new one, with an upgrade test.
public enum Schema {
  public static var migrator: DatabaseMigrator {
    var migrator = DatabaseMigrator()
    migrator.registerMigration("v1") { try $0.execute(sql: v1) }
    return migrator
  }

  private static let v1 = """
    -- What is known about one exercise. It outlives every plan.
    CREATE TABLE exercise_profile (
      exercise_id TEXT NOT NULL PRIMARY KEY,
      load_type TEXT NOT NULL CHECK (load_type IN ('dumbbell','barbell','plates','stack','assisted','bodyweight','cardio')),
      unit TEXT NOT NULL CHECK (unit IN ('kg','lb')),
      step REAL CHECK (step > 0),
      step_from REAL CHECK (step_from >= 0),
      weights TEXT,
      unit_confirmed INTEGER NOT NULL DEFAULT 0,
      calibrated_at TEXT,
      note TEXT,
      favorite INTEGER NOT NULL DEFAULT 0,
      CHECK ((step IS NOT NULL AND step_from IS NOT NULL) <> (weights IS NOT NULL))
    );

    CREATE TABLE plan (
      id TEXT NOT NULL PRIMARY KEY,
      name TEXT NOT NULL,
      status TEXT NOT NULL,
      weeks INTEGER NOT NULL CHECK (weeks > 0),
      position INTEGER NOT NULL
    );
    CREATE TABLE plan_day (
      id INTEGER PRIMARY KEY,
      plan_id TEXT NOT NULL REFERENCES plan(id) ON DELETE CASCADE,
      weekday INTEGER NOT NULL CHECK (weekday BETWEEN 1 AND 7),
      type TEXT NOT NULL CHECK (type IN ('resistance','cardio','rest')),
      name TEXT,
      cardio_program TEXT,
      cardio_minutes INTEGER,
      UNIQUE (plan_id, weekday)
    );
    CREATE TABLE plan_item (
      id INTEGER PRIMARY KEY,
      plan_day_id INTEGER NOT NULL REFERENCES plan_day(id) ON DELETE CASCADE,
      position INTEGER NOT NULL,
      exercise_id TEXT NOT NULL,
      original_exercise_id TEXT,
      name TEXT,
      sets INTEGER NOT NULL CHECK (sets > 0),
      min INTEGER NOT NULL CHECK (min > 0),
      max INTEGER NOT NULL CHECK (max >= min),
      unit TEXT NOT NULL CHECK (unit IN ('reps','seconds')),
      rest_seconds INTEGER NOT NULL CHECK (rest_seconds >= 0)
    );
    CREATE INDEX plan_item_day ON plan_item(plan_day_id, position);

    -- The plan is only remembered as text here, so changing or deleting it never touches a session.
    CREATE TABLE session (
      id INTEGER PRIMARY KEY,
      kind TEXT NOT NULL CHECK (kind IN ('resistance','cardio')),
      started_at TEXT NOT NULL,
      ended_at TEXT,
      plan_id TEXT,
      plan_name TEXT,
      day_name TEXT,
      weekday INTEGER,
      rest_started_at TEXT,
      rest_seconds INTEGER
    );
    CREATE INDEX session_started ON session(started_at);
    CREATE UNIQUE INDEX session_one_open ON session((ended_at IS NULL)) WHERE ended_at IS NULL;

    -- What a session asked for, copied from the plan when it started.
    CREATE TABLE session_exercise (
      id INTEGER PRIMARY KEY,
      session_id INTEGER NOT NULL REFERENCES session(id) ON DELETE CASCADE,
      position INTEGER NOT NULL,
      exercise_id TEXT NOT NULL,
      original_exercise_id TEXT,
      name TEXT,
      mode TEXT NOT NULL CHECK (mode IN ('normal','light','comeback')),
      sets INTEGER NOT NULL CHECK (sets > 0),
      min INTEGER NOT NULL,
      max INTEGER NOT NULL,
      unit TEXT NOT NULL CHECK (unit IN ('reps','seconds')),
      rest_seconds INTEGER NOT NULL,
      skipped INTEGER NOT NULL DEFAULT 0,
      UNIQUE (session_id, exercise_id)
    );

    CREATE TABLE set_log (
      id INTEGER PRIMARY KEY,
      session_id INTEGER NOT NULL REFERENCES session(id) ON DELETE CASCADE,
      exercise_id TEXT NOT NULL,
      position INTEGER NOT NULL,
      weight REAL CHECK (weight >= 0),
      weight_unit TEXT CHECK (weight_unit IN ('kg','lb')),
      weight_kg REAL,
      amount INTEGER NOT NULL CHECK (amount >= 0),
      amount_unit TEXT NOT NULL CHECK (amount_unit IN ('reps','seconds')),
      feel TEXT CHECK (feel IN ('easy','right','hard')),
      is_warmup INTEGER NOT NULL DEFAULT 0,
      logged_at TEXT NOT NULL,
      CHECK ((weight IS NULL) = (weight_unit IS NULL) AND (weight IS NULL) = (weight_kg IS NULL))
    );
    CREATE INDEX set_log_exercise ON set_log(exercise_id, session_id);
    CREATE INDEX set_log_session ON set_log(session_id, position);

    CREATE TABLE cardio_log (
      id INTEGER PRIMARY KEY,
      session_id INTEGER NOT NULL REFERENCES session(id) ON DELETE CASCADE,
      exercise_id TEXT NOT NULL,
      program TEXT,
      seconds INTEGER NOT NULL CHECK (seconds >= 0),
      distance_km REAL CHECK (distance_km >= 0),
      peak REAL,
      effort TEXT CHECK (effort IN ('talk','broken','none')),
      logged_at TEXT NOT NULL
    );
    CREATE INDEX cardio_log_session ON cardio_log(session_id);

    CREATE TABLE body_log (
      id INTEGER PRIMARY KEY,
      logged_at TEXT NOT NULL,
      weight_kg REAL CHECK (weight_kg > 0),
      measurements TEXT,
      photo TEXT
    );

    CREATE TABLE setting (
      key TEXT NOT NULL PRIMARY KEY,
      value TEXT NOT NULL
    );
    """
}
