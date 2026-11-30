# Security

## Reporting a problem

Please report security problems privately, through **Security → Report a vulnerability** on this repository, not in a public issue. This is a hobby project, so replies are best effort and there's no fixed response time.

In scope:

- the TuneDash app
- the TuneKit package (`TuneProtocol` and `tune-sim`)
- the CI workflows and scripts in this repository

TuneDash is meant to be read-only. It sends only `\r` and the `v@` version request to the ignition. Any way to make it send tuning or curve commands, or otherwise change the ignition's settings, counts as a security bug.

## Problems in the 123\TUNE+ itself

Weaknesses in the ignition's firmware or its Bluetooth link are outside this project's control. Report them to the manufacturer, 123ignition. The [upstream simulator's README](https://github.com/iafilius/123Tune-plus-Simulator#bugs) describes one such weakness, which its author reported to them.
