# Contributing

Run the offline test suites before opening a PR:

```bash
python3 scripts/test-public.py
node --test workers/eink-ai-proxy/test/worker.test.mjs
```

When reporting hardware issues, include your macOS version, CPU architecture, and Mic Pro firmware version. For new firmware revisions, start with read-only identity and state checks; any write path must preserve pre-write backups, message correlation, full-group parameter verification, and conflict checks.

Never commit Bluetooth MAC addresses, real serial numbers, recordings, personal wallpapers, signing materials, or API keys.
