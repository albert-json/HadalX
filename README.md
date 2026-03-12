# HadalX

A synthetic asset protocol on Stacks that provides deep-ocean exploration sector exposure. Users deposit STX as collateral to mint HDALX, a synthetic token that tracks the deep-ocean exploration sector. Positions are collateral-ratio enforced, oracle-priced, and subject to liquidation if undercollateralized.

---

## Features

- SIP-010 compatible synthetic token (HDALX, 6 decimals)
- Collateralized position management: mint, redeem, add/remove collateral
- On-chain oracle price feed with staleness protection (~1 hour / 144 blocks)
- Liquidation engine with 10% bonus incentive for liquidators
- Delegated transfers via approve/transfer-from allowance system
- Protocol fee of 0.3% on mint and redeem operations
- 1 billion HDALX maximum supply cap
- Owner-controlled pause switch and fee recipient address
- Minimum collateral ratio of 150%; liquidation threshold at 120%

---

## Contract Functions

### Initialization

#### `initialize`
| Parameter | Type | Description |
|---|---|---|
| `initial-oracle` | `principal` | Address of the first authorized price feed operator |
| `fee-recv` | `principal` | Address that receives protocol fees |

Sets the oracle address and fee recipient. Can only be called once by the contract owner.

---

### SIP-010 Token Functions

#### `transfer`
| Parameter | Type | Description |
|---|---|---|
| `amount` | `uint` | Token amount to transfer |
| `sender` | `principal` | Sending address (must equal `tx-sender`) |
| `recipient` | `principal` | Receiving address |
| `memo` | `(optional (buff 34))` | Optional memo |

Transfers HDALX tokens between principals.

#### `get-name`
Returns `"HadalX"`.

#### `get-symbol`
Returns `"HDALX"`.

#### `get-decimals`
Returns `u6`.

#### `get-balance`
| Parameter | Type | Description |
|---|---|---|
| `who` | `principal` | Address to query |

Returns the HDALX token balance of the given principal.

#### `get-total-supply`
Returns the current total circulating supply of HDALX.

#### `get-token-uri`
Returns the token metadata URI.

---

### Oracle / Price Feed

#### `set-price`
| Parameter | Type | Description |
|---|---|---|
| `new-price` | `uint` | Price in uSTX per 1,000,000 HDALX units (PRECISION) |

Updates the oracle price. Caller must be an authorized price feed operator.

#### `set-price-feed-operator`
| Parameter | Type | Description |
|---|---|---|
| `operator` | `principal` | Address to authorize or deauthorize |
| `authorized` | `bool` | `true` to grant, `false` to revoke |

Grants or revokes price feed operator rights. Owner only.

#### `get-oracle-price`
Returns the current price, block of last update, and whether the price is fresh (within 144 blocks).

---

### Position Management

#### `mint`
| Parameter | Type | Description |
|---|---|---|
| `collateral-amount` | `uint` | uSTX to deposit as collateral |
| `synth-amount` | `uint` | HDALX tokens to mint |

Opens or adds to a collateralized position. Transfers `collateral-amount` uSTX from the caller to the contract and mints `synth-amount` HDALX minus the 0.3% protocol fee. Requires a fresh oracle price and a resulting collateral ratio of at least 150%.

#### `redeem`
| Parameter | Type | Description |
|---|---|---|
| `burn-amount` | `uint` | HDALX tokens to burn |

Burns HDALX tokens and returns a proportional share of the position's collateral, minus a 0.3% fee on the returned collateral. If the full minted balance is burned, the position is closed. Partial redemptions must keep the remaining position above 150% collateral ratio.

#### `add-collateral`
| Parameter | Type | Description |
|---|---|---|
| `amount` | `uint` | uSTX to add to the position |

Deposits additional STX collateral into an existing position without minting new tokens. Improves the position's collateral ratio.

#### `remove-collateral`
| Parameter | Type | Description |
|---|---|---|
| `amount` | `uint` | uSTX to withdraw from the position |

Withdraws excess STX collateral from an existing position. The remaining collateral ratio must stay at or above 150% after removal.

---

### Liquidation

#### `liquidate`
| Parameter | Type | Description |
|---|---|---|
| `position-owner` | `principal` | Address of the undercollateralized position |
| `repay-amount` | `uint` | HDALX tokens to repay on behalf of the position |

Burns the caller's HDALX tokens to repay part or all of an undercollateralized position (below 120% collateral ratio). The liquidator receives a proportional share of the seized collateral plus a 10% liquidation bonus. Seized collateral is capped at the total available collateral in the position.

---

### Delegated Transfers

#### `approve`
| Parameter | Type | Description |
|---|---|---|
| `spender` | `principal` | Address authorized to spend tokens |
| `amount` | `uint` | Maximum tokens the spender may transfer |

Sets an allowance for a spender to transfer HDALX on behalf of the caller.

#### `transfer-from`
| Parameter | Type | Description |
|---|---|---|
| `amount` | `uint` | Token amount to transfer |
| `owner` | `principal` | Address tokens are transferred from |
| `recipient` | `principal` | Address tokens are transferred to |

Transfers tokens from `owner` to `recipient` using a previously granted allowance.

#### `get-allowance`
| Parameter | Type | Description |
|---|---|---|
| `owner` | `principal` | Token owner |
| `spender` | `principal` | Authorized spender |

Returns the current allowance between an owner and spender.

---

### Read-Only Queries

#### `get-position`
| Parameter | Type | Description |
|---|---|---|
| `user` | `principal` | Address to query |

Returns the position's collateral, minted tokens, block opened, current collateral ratio in basis points, and whether it is currently liquidatable.

#### `get-protocol-stats`
Returns global protocol state: total supply, total collateral, oracle price, oracle last update block, oracle freshness, accumulated fees, and pause status.

#### `get-required-collateral`
| Parameter | Type | Description |
|---|---|---|
| `synth-amount` | `uint` | Desired HDALX mint amount |

Returns the minimum uSTX collateral required to mint the given amount at the current oracle price and 150% minimum ratio.

#### `get-max-mintable`
| Parameter | Type | Description |
|---|---|---|
| `collateral-amount` | `uint` | uSTX collateral available |

Returns the maximum HDALX that can be minted for the given collateral at the current oracle price and 150% minimum ratio.

#### `is-liquidatable`
| Parameter | Type | Description |
|---|---|---|
| `user` | `principal` | Address to check |

Returns `true` if the user's position is below the 120% liquidation threshold.

#### `get-contract-info`
Returns static contract metadata: name, symbol, decimals, collateral ratios, liquidation penalty, protocol fee, and max supply.

---

### Admin Functions

#### `set-paused`
| Parameter | Type | Description |
|---|---|---|
| `paused` | `bool` | `true` to pause, `false` to resume |

Pauses or unpauses all state-changing operations. Owner only.

#### `set-fee-recipient`
| Parameter | Type | Description |
|---|---|---|
| `new-recipient` | `principal` | New fee collection address |

Updates the protocol fee recipient address. Owner only.

---

## Protocol Parameters

| Parameter | Value | Description |
|---|---|---|
| Minimum collateral ratio | 150% (15000 bps) | Required to open or maintain a position |
| Liquidation threshold | 120% (12000 bps) | Below this ratio a position can be liquidated |
| Liquidation penalty | 10% (1000 bps) | Bonus collateral awarded to liquidators |
| Protocol fee | 0.3% (30 bps) | Applied to mint (on synth amount) and redeem (on collateral returned) |
| Oracle staleness | 144 blocks (~1 hour) | Maximum age of a valid oracle price |
| Max supply | 1,000,000,000 HDALX | Hard cap on total synthetic tokens |
| Precision | 1,000,000 | 6 decimal places |

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) v2.0 or later
- [Node.js](https://nodejs.org) v18 or later (for frontend or scripts)
- [Stacks CLI](https://github.com/hirosystems/stacks.js) (optional, for deployment scripts)

### Setup

```bash
# Install Clarinet (macOS via Homebrew)
brew install clarinet

# Clone the repository
git clone https://github.com/your-org/hadalx
cd hadalx

# Verify the project structure
clarinet check
```

### Project Structure

```
hadalx/
├── contracts/
│   └── hadalx.clar          # Main synthetic asset contract
├── tests/
│   └── hadalx_test.ts       # Clarinet test suite
├── settings/
│   ├── Devnet.toml
│   ├── Testnet.toml
│   └── Mainnet.toml
└── Clarinet.toml
```

---

## Running Tests

```bash
# Run all tests against a simulated chain
clarinet test

# Run tests with verbose output
clarinet test --reporter verbose

# Open the Clarinet console for manual interaction
clarinet console
```

---

## Deployment

### Local Devnet

```bash
# Start a local Stacks devnet
clarinet integrate
```

### Testnet

1. Configure your deployer wallet in `settings/Testnet.toml`.
2. Fund the deployer address with testnet STX from the [Stacks faucet](https://explorer.hiro.so/sandbox/faucet?chain=testnet).
3. Deploy the contract:

```bash
clarinet deployments apply --manifest deployments/default.devnet-plan.yaml --testnet
```

4. After deployment, call `initialize` with your oracle operator address and fee recipient:

```bash
stx call_contract \
  --contract-address <DEPLOYER>.<CONTRACT-NAME> \
  --function-name initialize \
  --args <ORACLE-PRINCIPAL> <FEE-RECIPIENT-PRINCIPAL> \
  --network testnet
```

### Mainnet

1. Audit the contract thoroughly before mainnet deployment.
2. Configure `settings/Mainnet.toml` with a funded mainnet deployer wallet.
3. Deploy:

```bash
clarinet deployments apply --manifest deployments/default.mainnet-plan.yaml --mainnet
```

4. Call `initialize` on-chain to set the oracle operator and fee recipient.
5. Grant price feed operator access to your oracle service using `set-price-feed-operator`.
6. Verify the deployment on the [Stacks Explorer](https://explorer.hiro.so).

---

## Post-Deployment Checklist

- [ ] `initialize` called with correct oracle and fee recipient addresses
- [ ] Price feed operator authorized via `set-price-feed-operator`
- [ ] Oracle service configured to call `set-price` at least once every 144 blocks
- [ ] `get-oracle-price` returns `is-fresh: true`
- [ ] Test mint with a small collateral amount
- [ ] Verify `get-protocol-stats` reflects correct state
- [ ] Confirm `set-paused` works as expected for the owner

---

## License

MIT