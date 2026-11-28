# Contributing

* Code lives in `src/` and syncs to Studio with Rojo; never edit synced scripts directly in Studio.
* Engines in `src/shared` must stay pure (no Instances, no services) so server and client share them.
* Every remote action validates its payload with `Net/Check` and has a rate limit.
* Add or update a spec in `src/tests` for engine changes; run the Studio test runner before committing.
* Keep docs (`PROJECT_STATUS.md`, `TESTING.md`, system docs) in step with the code.
* Commit messages: imperative summary line, body explaining why.
