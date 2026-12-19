.PHONY: build test test-invariant fmt demo deploy-local

build:
	forge build

test:
	forge test

# Stateful invariant campaign only, at CI depth.
test-invariant:
	FOUNDRY_PROFILE=ci forge test --match-contract InvariantTest

fmt:
	forge fmt
	demo:
	forge script script/Demo.s.sol
	forge script script/HiddenDemo.s.sol
	forge script script/ExamplesDemo.s.sol
	forge script script/CancelDemo.s.sol
	forge script script/PracticeDemo.s.sol
	forge script script/DiscoveryDemo.s.sol

# Needs anvil running on :8545 (see docs/deploy.md).
deploy-local:
	forge script script/Deploy.s.sol --rpc-url http://127.0.0.1:8545 --broadcast --private-key 0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80
