# Changelog

## 1.0.13-claude.2

Bridge image: `ghcr.io/heff2010/shark2mqtt:1.11.0-claude.1`, based on the
original bridge's v1.11.0:

- **Login:** a failed Shark login no longer restarts the app over and over.
  The bridge backs off, keeps using the saved token where it can, and tries a
  browser login at most 3 times a day. A `shark2mqtt_authstate.json` file now
  sits next to the token file.
- **Accurate status:** entities show unavailable when the bridge is down or
  the cloud reports the robot offline. Clean Mode keeps its value across
  restarts.
- **Polling:** fast only while the robot is cleaning, returning, paused, on a
  job, or between the passes of a Deep run.
- Fewer cloud calls, and a limit on how fast commands are sent.
- Entity IDs are unchanged.

## 1.0.13-claude.1

Bridge image: still `ghcr.io/heff2010/shark2mqtt:1.5.5-claude.5`.

- Brings in the original app's changes up to its 1.0.13: the **Floor plan
  image**, **Show floor scan** and **Ayla merge** options, a boolean option
  turned off now reaches the bridge, and the app waits up to two minutes for
  the MQTT broker's details at startup instead of falling back at once.
- The original app's own browser login and pause options are already in this
  app under the same names, and keep this app's defaults (browser login off).

## 1.0.8-claude.5

Bridge image: `ghcr.io/heff2010/shark2mqtt:1.5.5-claude.5`

- **Deep runs:** if the robot stops partway through, the vacuum now shows
  **Paused** instead of Idle, and status updates stay fast while it sits on
  the dock between the vacuum and mop passes.

## 1.0.8-claude.4

Bridge image: `ghcr.io/heff2010/shark2mqtt:1.5.5-claude.4`, which brings in
the original bridge's changes since 1.5.5:

- **Clean mode** on wet/dry robots such as the UR2850 now offers **Wet** and
  **Dry** instead of Normal and Matrix, and room buttons clean wet or dry to
  match. A new **Deep** button runs a dry pass then a mop pass.
- New **Floor plan** image entity, drawn from the robot's room map.
- New dock water tank sensors, on docks that report them.
- Entity IDs are unchanged. In side by side mode the new entities get the
  `claude` prefix too.

## 1.0.8-claude.3

- **Save log to files** (new, on by default): the log is also written to one
  file per day in `share/claude_shark2mqtt/logs`, so it outlives the Home
  Assistant log view. Files older than **Days of log files to keep** (14 by
  default) are deleted automatically.
- Corrected the example entity IDs in the docs and the log: side by side
  entities are named like `vacuum.sharkvac_claude`.

## 1.0.8-claude.2

Bridge image: `ghcr.io/heff2010/shark2mqtt:1.5.5-claude.3`

- Shows **Docked** instead of Cleaning while the robot empties its bin at the
  dock in the middle of a job. The job stays active, so fast polling continues.

## 1.0.8-claude.1

First release of Claude Shark2MQTT. Bridge image:
`ghcr.io/heff2010/shark2mqtt:1.5.5-claude.2`

- **Own app identity**, so it installs alongside the original Shark2MQTT app.
- **Side by side mode** (on by default): separate MQTT topics and entity IDs
  prefixed with `claude`, so both apps can run at once without clashing.
- **Shark token option**: paste a token from the Firefox token saver instead of
  using the browser login. The browser login is off by default.
- **Pause command value** option (1 or 0). The UR2850 needs 0 to pause.
- **More accurate status** on robots that report a system status code and a
  cleaning job (such as the UR2850): Paused, Returning and Docked are shown
  correctly, and a scheduled run that the cloud reports as docked shows as
  Cleaning.
- New **System Status Code** and **Job Active** entities on those robots.
- **Stop** no longer crashes when the robot's mode is unknown.
