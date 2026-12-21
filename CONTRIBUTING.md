# Contributing to Idle Token

Start with a reproducible problem. For provider changes include a synthetic response and the expected scheduling decision. Never post live credentials, account identifiers, real prompts, task history or private schedules.

1. Create a branch from main.
2. Keep changes small and preserve decoding of existing saved plans.
3. Run the offline tests from the [README](README.md#build-and-test). Use synthetic data for reset boundaries, inactive accounts and interrupted tasks.
4. Format Swift with `swift format format -i IdleTokenSource/*.swift` and Python with `black portable`.
5. Open a pull request with the behavior change, tests, OS and any untested paths. For interface changes use screenshots with invented data.

Preserve the user's opt-in, per-provider restrictions, reserve checks and default paused state. New data collection, third-party transfers or write access need explicit review. Do not use personal schedules as fixtures.
