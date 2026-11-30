# Notes for Claude

## Poll gently

Waiting on something remote (a GitHub Actions run, a release download): use
`gh run watch <id> --interval 30`, or a loop that sleeps 20s or more between checks and gives up after
a few minutes. Never a tight `curl` loop.
