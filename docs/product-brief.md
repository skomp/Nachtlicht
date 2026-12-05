# Project Handoff: Native macOS Display Comfort Utility

Project name: **Nachtlicht**

## Objective

Build a lightweight, native macOS menu bar application that combines the functionality of f.lux with the advanced display controls offered by Sundown.

The application should provide fine-grained control over display color temperature, software-based brightness reduction, deep red filtering, and automatic transitions throughout the day.

This is primarily a personal-use project, with the option of releasing it as open-source software later.

The goal is functional parity, not a visual clone of an existing product.

## Development workflow

Use the Superpowers skills throughout this project.

Start with `superpowers:brainstorming`. Treat this document as the initial product brief, not as a finalized technical specification.

- Research existing implementations and macOS API capabilities.
- Identify technical risks before committing to an architecture.
- Discuss relevant product and architectural decisions with me.
- Produce a design specification.
- Once approved, use `superpowers:writing-plans`.
- Follow a test-driven, incremental implementation approach.
- Use subagents for implementation and independent code reviews where appropriate.

Do not start implementing the application before the design has been agreed upon.

## Reference applications

Investigate these applications for functionality, UX concepts, and technical approaches:

- Sundown: https://trysundown.com/
- f.lux: https://justgetflux.com/
- Abendrot: https://abendrot.app/
- Dimit: https://azakapro.github.io/dimit/
- Lunar: https://lunar.fyi/
- BetterDisplay: https://betterdisplay.pro/

Sundown is the primary functional reference.

Investigate the source code of relevant open-source implementations, particularly their display manipulation techniques. Reuse existing code only where licensing permits and preserve all required attribution.

Do not reverse-engineer proprietary binaries or reproduce proprietary assets.

## Target environment

Primary development and deployment target:

- Apple Silicon
- MacBook Air M5
- macOS Tahoe 26
- Built-in display and potentially external displays
- Local development using macOS command-line tooling

Backward compatibility with older macOS versions and Intel Macs is not an initial requirement.

Prefer Swift, SwiftUI, and AppKit where appropriate. Avoid Electron, embedded web views, and unnecessary runtime dependencies.

The project must be buildable and testable from the command line.

## Product requirements

### 1. Color temperature

- Adjustable color temperature from approximately 6500 K down to 500 K.
- Smooth, continuous adjustment without visible flickering.
- Independent control of color temperature and brightness.
- Immediate preview when adjusting settings.
- Ability to restore the original display appearance.
- A dedicated deep red mode that suppresses blue and green output as far as technically possible.

At extreme settings, distinguish nominal color temperature from actual RGB channel manipulation. Do not imply that a software-defined Kelvin value represents a physically calibrated measurement.

### 2. Automatic scheduling

Support configurable display profiles for different times of day:

- Daytime
- Evening
- Nighttime
- Morning

Each profile should support its own color temperature and brightness settings.

Scheduling should support:

- Sunrise and sunset based on geographical location.
- User-defined fixed times.
- User-defined bedtime and wake-up time.
- Configurable transition durations.
- Smooth interpolation between profiles.
- Correct handling of daylight saving time, timezone changes, sleep, and wake.
- Temporary manual overrides with configurable expiration.

Calculate sunrise and sunset locally, without requiring an external API.

Allow manually configured geographical coordinates so that location permissions are optional.

### 3. Software-based dimming

Provide brightness reduction independently of the physical backlight.

- Allow dimming below the minimum brightness supported by macOS.
- Allow software dimming and color temperature adjustment simultaneously.
- Avoid unnecessary color distortion.
- Maintain usable contrast and readability.
- Prevent accidental configuration of a completely unusable black screen.

Investigate an optional flicker-reduction mode that keeps the physical backlight at a configurable higher brightness while reducing perceived brightness through software.

Do not assume that this eliminates PWM or temporal dithering on every display. Validate actual capabilities and document hardware limitations.

### 4. Ambient light adaptation

Investigate whether the built-in ambient light sensor can be accessed reliably.

If technically feasible:

- Adapt software brightness to ambient light.
- Support configurable sensitivity and brightness limits.
- Smooth sensor readings to prevent abrupt changes.
- Avoid oscillations and constant brightness adjustments.
- Allow ambient adaptation to be disabled independently of scheduling.

This feature must not compromise the reliability of the core application.

### 5. Multiple displays

Support built-in and external displays.

- Individual brightness and temperature settings.
- Optional synchronization across displays.
- Persistent configuration associated with stable display identifiers.
- Graceful handling of unsupported displays.
- Correct handling of connecting, disconnecting, and rearranging displays.
- Restore display configuration after sleep and wake.

Investigate whether different displays require different rendering backends.

### 6. Application-specific exceptions

Allow users to temporarily disable display adjustments:

- Globally.
- For a configurable duration.
- While selected applications are in the foreground.

Typical use cases include photography, video editing, design work, and gaming.

The application should automatically restore the appropriate scheduled profile when an exception ends.

### 7. Menu bar interface

The application should primarily live in the macOS menu bar, without a permanent Dock icon.

The main popover should expose:

- Color temperature slider.
- Software brightness slider.
- Current profile and scheduling status.
- Automatic/manual mode.
- Deep red mode.
- Temporary disable control.
- Display selection where applicable.
- Access to settings.
- Quit.

Use native macOS design conventions. Keep everyday controls immediately accessible.

More advanced configuration belongs in a dedicated settings window.

Support keyboard navigation, VoiceOver, and global keyboard shortcuts for common operations.

### 8. Persistence and lifecycle

- Persist settings locally.
- Optional launch at login.
- Restore the correct scheduled state when launched.
- Handle sleep, wake, screen locking, and display configuration changes.
- Respond correctly to system appearance and brightness changes.
- Restore display adjustments on normal application termination.
- Investigate recovery strategies for crashes and forced termination.
- Provide an emergency reset mechanism that remains usable even with extreme display settings.

## Technical investigation

The highest-risk component is display manipulation on modern macOS and Apple Silicon.

Investigate this before investing heavily in UI development.

### Rendering approaches

Evaluate at least:

- CoreGraphics display transfer functions and gamma tables.
- AppKit-based display overlays.
- Other supported macOS display APIs.
- Relevant approaches used by existing open-source applications.

Private APIs may be investigated but should not become a core dependency without explicit discussion and approval.

Evaluate each approach against:

- Compatibility with Apple Silicon and macOS Tahoe.
- Color temperature range.
- Independent software brightness control.
- Ability to suppress individual RGB channels.
- HDR behavior.
- Interaction with Night Shift and True Tone.
- Fullscreen applications and Spaces.
- Screenshots and screen recordings.
- Multiple displays.
- Display sleep and wake.
- CPU and GPU overhead.
- Required system permissions.
- Recovery after crashes.

Do not assume that APIs documented for older macOS versions still behave correctly on current hardware.

Build a minimal technical spike to validate the preferred approach on the target Mac before committing to the production implementation.

## Architectural preferences

Keep the architecture simple, modular, and testable.

Consider separating the following responsibilities:

- Display discovery and lifecycle management.
- Display transformation and rendering.
- Color transformation mathematics.
- Scheduling and profile interpolation.
- Ambient light adaptation.
- Application-specific exceptions.
- Configuration persistence.
- Application state.
- User interface.

A rendering abstraction, potentially a Swift protocol, should allow alternative display manipulation strategies without coupling the entire application to a specific macOS API.

However, do not introduce abstractions solely for hypothetical future requirements.

Prefer:

- Native platform capabilities.
- Explicit state transitions.
- Deterministic business logic.
- Dependency injection where it improves testability.
- Event-driven updates instead of continuous polling.
- Minimal external dependencies.

Avoid unnecessary framework layers, generic plugin systems, and premature optimization.

## Non-functional requirements

### Performance

The application should be suitable for continuous operation.

- Negligible CPU usage while idle.
- Low memory footprint.
- Minimal battery impact.
- No unnecessary background polling.
- No continuously running rendering loop when display settings are stable.
- Smooth transitions without visible stuttering.

Measure actual resource consumption rather than merely asserting that the implementation is lightweight.

### Privacy

The application must be fully functional offline.

- No accounts.
- No telemetry.
- No analytics.
- No subscriptions.
- No license verification.
- No cloud services.
- No mandatory network requests.

### Reliability

Display usability takes priority over every other feature.

The application must never intentionally leave the user without a practical way to restore normal display output.

Unsupported functionality should degrade gracefully rather than causing the entire application to fail.

### Maintainability

- Clear source code and project structure.
- Reproducible command-line build.
- Documented architectural decisions.
- Minimal dependency footprint.
- Automated tests for deterministic logic.
- Documented manual verification procedures for hardware-dependent behavior.

## Testing strategy

Automated tests should cover:

- Color transformation mathematics.
- Brightness transformations and safety limits.
- Profile scheduling.
- Sunrise and sunset calculations.
- Interpolation.
- Midnight and daylight saving time boundaries.
- Manual override expiration.
- Application exception state transitions.
- Configuration persistence and migration.
- Display lifecycle behavior using test doubles.

Hardware-dependent behavior requires explicit manual verification.

In particular, do not treat successful API calls or passing unit tests as evidence that the actual physical display output is correct.

## Suggested delivery milestones

### Milestone 0 — Technical feasibility

Validate display manipulation on the target hardware.

Demonstrate:

- Adjustable color temperature.
- Deep red output.
- Independent software dimming.
- Reliable restoration of normal output.

Resolve the most significant platform-specific risks.

### Milestone 1 — Core application

Deliver a functional menu bar application with:

- Manual temperature adjustment.
- Manual software brightness adjustment.
- Red mode.
- Persistent settings.
- Temporary disable.
- Emergency reset.

### Milestone 2 — Automation

Implement:

- Configurable profiles.
- Sunrise and sunset scheduling.
- Smooth transitions.
- Manual override expiration.
- Sleep and wake handling.
- Launch at login.

### Milestone 3 — Advanced functionality

Implement:

- Multiple displays.
- Application-specific exceptions.
- Ambient light adaptation, if feasible.
- Optional flicker-reduction mode.
- Keyboard shortcuts.

### Milestone 4 — Hardening and distribution

- Performance measurements.
- Hardware compatibility verification.
- Error handling and recovery.
- Accessibility review.
- Application packaging.
- Installation documentation.
- Open-source license, if agreed upon.

## Definition of done

The application is successful when I can uninstall f.lux, use this application as my everyday display comfort utility, and obtain the advanced functionality that makes Sundown attractive without requiring a subscription or external service.

The application should feel like a small, reliable native macOS utility rather than a software platform.
