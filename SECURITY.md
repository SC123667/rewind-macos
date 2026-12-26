# Security and recovery

Report vulnerabilities privately using the repository’s **Security → Report a vulnerability** control when enabled. If unavailable, request a private contact channel from a maintainer without posting details. Use a synthetic reproducer. Include the release, macOS version, affected operation and expected safety boundary. Omit source trees, real prompts, session logs, vaults, credentials, hook JSON and absolute paths.

The latest preview receives fixes. Keep independent backups. A vault contains plaintext or compressed source, prompts, indexes, paths, prior hook configurations and recovery records. Store it in a private location. Exclusions affect future collection and exports. Existing snapshots can still contain sensitive material. Review generated patches, exports and diagnostics before sharing. Local rules never guarantee secret detection.

After an unexpected write, pause recording and other writers. Preserve the affected directory and the entire vault separately. Inspect Health and Backups before further writes. Prefer extracting into a separate directory when uncertain. Keep the original disk mounted during recovery. Never approve an unrecognized client command.

Trial commands execute with the user's privileges. Review dependencies and scripts before running them. Worktrees share Git administration data. Use a separate copy for stronger separation. Erasing an item in Rewind cannot erase exported or shared copies, filesystem snapshots or editor logs. A copied vault leaves the old one intact. An encrypted volume protects data while locked. Keep a separate backup and a reliable way to retrieve its passphrase. Release checks are optional and contact the GitHub API.

## 1.2 recovery and test boundaries

Read [Privacy and storage](docs/Privacy.md). Archive hashes detect accidental corruption. Import only trusted archives. Even when the command is a test runner, the project's scripts have the user's normal file and network access. A copy and a time limit cannot contain untrusted code. Signed-update builds need a separately secured signing key. The local preview excludes the updater framework.

Review Git repositories, hooks, filters and test commands before granting access. Staging updates the shared Git index. Review all staged paths before committing. Keep exported patches, verification records and worktrees private.
