# ADR 0002: Schedule semantics

Status: accepted (2026-12-05)

## Context

The schedule has four profiles: morning, day, evening and night. Each profile starts at an anchor and fades in over its own transition time. The anchors can be sunrise, sunset, a clock time, bedtime or wake time, each with an offset of up to ±12 h. Anchors can be out of order: a summer sunrise can come before wake time, and an offset can push a start past midnight. The engine (`Schedule.target`, in `Sources/NachtlichtCore/Schedule.swift`) is a pure function of the instant, the config and the calendar. These rules define what it computes.

## Rules

1. **Anchors for local day D.** `clock` is that time on D. `wake` is the wake time on D. `bedtime` is the bedtime on D, or on D+1 if the bedtime's time of day is strictly before the wake time's. `sunrise` and `sunset` come from `Solar`. They are absolute instants, which may fall on D±1, and the engine uses them as they are. Without a location, or in polar day or night, they fall back to 07:00 and 19:00. Offsets are added after the anchor is resolved. A local time that does not exist on a DST day resolves to the next time that does (`.nextTime`), so 02:30 on 2027-03-28 in Berlin becomes 03:00.
2. **Order.** Each day's starts are taken in the order morning, day, evening, night and made monotonic: `s_day = max(s_day, s_morning)`, and so on. Then every start of day D is capped at the next day's morning: `s_X = min(s_X, s_morning(D+1))` for day, evening and night. As a result, the whole timeline only moves forward, even with extreme offsets. Example: in summer, evening = sunset + 720 would land at 09:33 on D+1, but it is capped at D+1's 07:00 morning.
3. **Collapsing (cyclic).** A profile whose start equals the next profile's start is dropped, and the later profile wins. "Next" is cyclic: for night it is D+1's morning. `profileStarts(on:)` omits dropped profiles.
   - Expected example: in Berlin on 2026-06-21 and on 2027-03-27 (sunrise 05:52 CET), sunrise + 60 comes before the 07:00 wake. Day is clamped to 07:00, and morning is dropped for that day.
4. **Transitions.** The transition into profile P runs over `[max(s_P − T_P, s_prev), s_P]`. Here prev is the previous remaining profile, which may come from D−1. The value is constant between transitions.
5. **Value.** Before the transition into P starts, the value is prev's. Inside the transition it is `interpolate(prev, P, (t − tStart)/(s_P − tStart))`. Kelvin is interpolated in mired; deepRed and brightness are interpolated linearly. A zero-length transition is a step.
6. **Next update.** Inside a transition, `nextUpdate = min(t + 15 s, s_P)`. Otherwise it is the start of the next transition, which may be on D+1. Nothing polls while the value is stable.
7. **Status.** `activeProfile` is the last profile whose start ≤ t. `transitioningTo` is P while t is inside the transition into P (tStart ≤ t < s_P). `nextProfile` and `nextTransitionStart` describe the next transition that has not started yet.

## Consequences

- To find the segment containing t, the engine builds the starts for days D−2 to D+3. Offsets are at most ±12 h and each day's starts lie within `[s_morning(D), s_morning(D+1)]`. Day D−2 therefore has a start at or before t, and days D+2 and D+3 give at least two starts after t, enough for the current transition and the one after it.
- If the time zone changes, the same instant is evaluated on the new local day. No extra state is needed.
- On DST days each profile is entered at most once per local day. A day that is shorter or longer than usual does not repeat a profile. A profile is dropped only by collapsing (rule 3).
