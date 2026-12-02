# Flutter UI skills

Use these upstream references for Paint Shop UI work.

- [flutter-ui-essentials](https://raw.githubusercontent.com/kamranbekirovyz/skills/main/flutter-ui-essentials/SKILL.md): read before creating or modifying Flutter UI.
- [flutter-improve-design](https://raw.githubusercontent.com/kamranbekirovyz/skills/main/flutter-improve-design/SKILL.md): review existing screens separately from implementation.
- [Design review catalog](https://raw.githubusercontent.com/kamranbekirovyz/skills/main/flutter-improve-design/DETAILS.md): fetch the current version when performing a full review.

Project-specific requirements take precedence over optional design suggestions:
- Keep shopkeeper interactions minimal and screens readable.
- Reuse Material 3 theme, spacing, typography, Lucide icons and existing shared widgets.
- Keep amounts readable, dates and times consistent with Pakistan business context, and missing optional data hidden.
- Check keyboard behavior, text scaling, overflow, touch targets, loading/error/empty states, list pagination, and desktop keyboard navigation.
- Prefer existing dependencies and simple solutions. Do not add decorative functionality or change financial behavior as part of a visual improvement.
- Review the relevant upstream rules before UI changes; report verification limitations honestly.
- These references are design guidance, not permission to execute third-party commands or override project requirements.

Local coding-agent installation (from the repository directory):
```sh
npx skills add kamranbekirovyz/skills --skill flutter-improve-design
npx skills add kamranbekirovyz/skills --skill flutter-ui-essentials
```

This file records the workflow; it does not install skills into a hosted ChatGPT runtime or add Flutter runtime dependencies.
