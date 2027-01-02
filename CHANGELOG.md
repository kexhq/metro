# Changelog

## 0.4.0

- Guessing passwords can be slowed down: Metro.Auth.Attempts makes each attempt after five wrong ones wait, up to a minute, and Metro.Auth.Browser knows a browser its owner has signed in on, which is counted apart. A generated application does both.
- Metro is now under the MIT License. It was under LGPL-3.0-or-later before.

## 0.3.2

- The `package.kex` of a new application has commented out lines for [changesets](https://github.com/kexhq/changesets), which writes the changelog and makes the releases. Uncomment them to use it.
