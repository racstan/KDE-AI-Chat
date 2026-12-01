# Contributing

Thanks for wanting to help with KDE AI Chat. Bug reports, ideas, translations and code are all welcome.

## Reporting

- **Bugs and ideas:** open an [issue](https://github.com/racstan/KDE-AI-Chat/issues/new/choose); the forms ask for what's needed (widget version, Plasma and Qt, mode).
- **Questions and setup help:** [Discussions](https://github.com/racstan/KDE-AI-Chat/discussions), or first the [wiki](https://github.com/racstan/KDE-AI-Chat/wiki) and [troubleshooting](docs/troubleshooting.md).
- **Security problems:** privately, as [SECURITY.md](SECURITY.md) says. Never a public issue.
- Never paste a real API key, password or private chat anywhere here.

## Code

1. Read [docs/development.md](docs/development.md): it shows how to run the widget in a sandbox without touching your desktop, and how to run the tests.
2. Make a branch from `master`, keep the change small and focused, and link the issue in the pull request.
3. Before you open the pull request:
   - `pytest -q` passes (QML tests need Plasma 6; CI runs them).
   - `python scripts/check_file_sizes.py` passes (source files stay under 400 lines).
   - Every visible text goes through `i18n`, and every new setting has its short plain-words explanation.
   - Changes users notice get a line under **Unreleased** in [changelog.md](changelog.md).
4. The look follows the [KDE Human Interface Guidelines](https://develop.kde.org/hig/) and the Plasma theme.

## Translations

See [docs/translating.md](docs/translating.md).

## License

By contributing you agree that your contribution is released under the project's [license](LICENSE) (PolyForm Noncommercial 1.0.0).
