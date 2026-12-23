.PHONY: build test test-invariant fmt demo deploy-local snapshot snapshot-check check-docs

build:
	forge build

test:
	forge test

# Stateful invariant campaign only, at CI depth.
test-invariant:
	FOUNDRY_PROFILE=ci forge test --match-contract InvariantTest

fmt:
	forge fmt

# Exact gas numbers for the benchmark suite (deterministic tests
# only, so the snapshot is stable). Regenerate after an intended
# gas change and commit the diff with the change.
snapshot:
	forge snapshot --match-contract GasBenchmarksTest --snap .gas-snapshot

snapshot-check:
	forge snapshot --match-contract GasBenchmarksTest --snap .gas-snapshot --check --tolerance 15

demo:
	forge script script/Demo.s.sol
	forge script script/HiddenDemo.s.sol
	forge script script/ExamplesDemo.s.sol
	forge script script/CancelDemo.s.sol
	forge script script/PracticeDemo.s.sol
	forge script script/DiscoveryDemo.s.sol
	forge script script/TagsDemo.s.sol
	forge script script/CardsDemo.s.sol
	forge script script/SeasonCardsDemo.s.sol

# Needs anvil running on :8545 (see docs/deploy.md). The key below
# is anvil account 0's public, well-known dev key: it is printed in
# every Foundry tutorial, holds nothing, and must never be used on
# a network with real value.
deploy-local:
	forge script script/Deploy.s.sol --rpc-url http://127.0.0.1:8545 --broadcast --private-key 0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80

# Docs/code agreement guard: example counts and savings, the
# verify-contract library list against the compiled artifact's
# linkReferences, internal links, stub markers. Needs a build
# first for the artifact; the unit tests cover the parsers.
check-docs:
	forge build
	python3 tools/check_docs.py
	python3 -m unittest discover -s tools
