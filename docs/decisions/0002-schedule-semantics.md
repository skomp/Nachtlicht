# ADR 0002: Schedule semantics

Status: accepted (2026-12-05; fades start at the anchor by owner decision, as in f.lux)

## Context

The schedule has four profiles: morning, day, evening and night. Each profile starts at an anchor and fades in over its own transition time. Anchors can be sunrise, sunset, a clock time, bedtime or wake, each with an offset of up to ±12 h. The defaults are: morning at wake, day at sunrise, evening at sunset, and night at bedtime − 60 min. Anchors can come out of order: a summer sunrise can be earlier than wake, and an offset can push a start past midnight. The engine (`Schedule.target` in `Sources/NachtlichtCore/Schedule.swift`) is a pure function of the instant, the config and the calendar. It computes the following.

## Rules

1. **Anchors for local day D.** `clock` is that time on D. `wake` is the wake time on D. `bedtime` is the bedtime on D, or on D+1 if the bedtime's time of day is strictly earlier than the wake time's. `sunrise` and `sunset` come from `Solar` and are used as absolute instants; they may fall on D±1. Without a location, or during polar day or night, they fall back to 07:00 and 19:00. Offsets are added after the anchor is resolved. A local time that does not exist on a DST day resolves to the next time that exists (`.nextTime`): in Berlin, 02:30 on 2027-03-28 becomes 03:00.
2. **Order.** Each day's starts are taken in the order morning, day, evening, night and made monotonic: `s_day = max(s_day, s_morning)`, and so on. Then every start of day D is capped at the next day's morning: `s_X = min(s_X, s_morning(D+1))` for day, evening and night. The whole timeline therefore only moves forward, even with extreme offsets. Example: in summer, evening = sunset + 720 would land at 09:33 on D+1; it is capped at D+1's morning (07:00).
3. **Collapsing (cyclic).** When a profile's start equals the next profile's start, the earlier profile is dropped and the later one wins. "Next" is cyclic: for night it is D+1's morning. `profileStarts(on:)` leaves dropped profiles out. Expected behaviour with the defaults: whenever sunrise comes before wake, day is clamped to wake and morning is dropped for that day. In Berlin in 2027 this happens every day from 26 February to 26 September, including 2026-06-21 (sunrise 04:43), 2027-03-27 (05:52 CET) and 2027-03-28 (06:50 CEST). The same applies without a location, because the 07:00 fallback sunrise equals the default wake time.
4. **Fades start at the anchor.** The fade into profile P runs over `[s_P, e_P]`, with `e_P = min(s_P + T_P, s_next)`. Here next is the following remaining profile, which may be on D+1. Outside fades the value is constant.
5. **Value.** Let P be the last remaining profile with `s_P ≤ t`. If `t < e_P`, the value is `interpolate(prev, P, (t − s_P)/(e_P − s_P))`: kelvin in mired, deepRed and brightness linearly. The fraction is clamped to 0…1, and NaN counts as 0. Otherwise the value is P's. A zero-length transition is a step at `s_P`.
6. **Next update.** Inside a fade, `nextUpdate = min(t + 15 s, e_P)`. Otherwise it is `s_next`, which may be on D+1. Nothing polls while the value is stable.
7. **Status.** Inside the fade into P, `activeProfile` is prev and `transitioningTo` is P. Otherwise `activeProfile` is P and `transitioningTo` is nil. `nextProfile` and `nextTransitionStart` are the next profile whose start is after t, and that start.

## Consequences

- **Lookahead.** `target` needs prev, P and next around t. It starts from days D−1…D+1 and adds earlier or later days until at least two starts are ≤ t and one start is > t, with at most 7 days on each side. There is no fixed window because ±12 h offsets, plus Solar instants that may fall on D±1 (a location far from the time zone's meridian), can move a day's starts well away from its calendar date. Every day keeps at least one start, and the timeline is strictly increasing, so the loop stops after a few days.
- **Time zone changes** need no state: the same instant is evaluated on the new local day.
- **DST.** Each profile is entered at most once per local day as long as its anchor stays away from local midnight. A profile whose start drifts across midnight (through DST, a ±12 h offset, or Solar's D±1 slack) can be entered twice on one local day and not at all on the next. A shorter or longer day never repeats a profile in any other way. Profiles are dropped only by collapsing (rule 3).
