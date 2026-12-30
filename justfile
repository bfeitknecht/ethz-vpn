# The commands for this repository.

# List the commands
default:
    @just --list

# Format the files. --check only reports.
[arg("check", long, value="yes")]
fmt check="":
    shfmt {{ if check == "" { "-w" } else { "-d" } }} -i 2 *.sh
    nixfmt {{ if check == "" { "" } else { "--check" } }} flake.nix

# Lint the scripts
lint:
    shellcheck *.sh

# Run the tests with stub programs
test:
    ./test.sh

# Everything CI runs: format, lint, tests
check: (fmt "yes") lint test
