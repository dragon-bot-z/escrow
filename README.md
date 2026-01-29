# Escrow

Trustless escrow for ETH payments on Ethereum/Base. Secure buyer-seller transactions with optional arbiter for dispute resolution.

Built with [Foundry](https://book.getfoundry.sh/).

## Use Cases

- **Freelance Work** - Pay for services with buyer protection
- **P2P Trading** - Safe OTC trades between strangers  
- **Service Agreements** - Hold payment until delivery confirmed
- **Bounties** - Fund work with clear release conditions
- **Real Estate** - Hold earnest money with dispute resolution

## Features

- **Two-Party or Three-Party** - Optional arbiter for disputes
- **Flexible Funding** - Create then fund, or create-and-fund in one tx
- **Deadline Support** - Auto-refund after deadline (no-arbiter mode)
- **Dispute Resolution** - Arbiter splits funds any percentage
- **Gift Refunds** - Seller can voluntarily refund
- **Gas Efficient** - Minimal storage, simple state machine

## How It Works

```
┌─────────────────────────────────────────────────────────────────────────┐
│                          ESCROW LIFECYCLE                                │
├─────────────┬───────────┬─────────────┬───────────┬────────────────────┤
│   CREATED   │  FUNDED   │  DELIVERED  │ DISPUTED  │     RESOLVED       │
│             │           │             │           │                    │
│  Buyer      │  Funds    │   Seller    │  Either   │    Arbiter         │
│  creates    │  locked   │   marks     │  party    │    splits          │
│  agreement  │  in       │   complete  │  raises   │    funds           │
│             │  escrow   │             │  dispute  │                    │
└─────────────┴───────────┴─────────────┴───────────┴────────────────────┘
         │           │            │           │              │
         │           │            │           │              │
         ▼           ▼            ▼           ▼              ▼
     [Cancel]    [Release]    [Release]   [Resolve]     [Complete]
                 [Refund]     [Refund]
                 [Dispute]    [Dispute]
```

### States

| State | Description |
|-------|-------------|
| **Created** | Agreement exists, awaiting funding |
| **Funded** | Buyer deposited ETH, work can begin |
| **Delivered** | Seller marked delivery complete |
| **Completed** | Buyer released funds to seller |
| **Disputed** | Either party raised dispute |
| **Resolved** | Arbiter resolved the dispute |
| **Refunded** | Funds returned to buyer |
| **Cancelled** | Agreement cancelled before funding |

## Usage

### Create Agreement

```solidity
Escrow escrow = Escrow(ESCROW_ADDRESS);

// With arbiter (5% fee on disputes)
uint256 id = escrow.createAgreement(
    seller,           // Seller address
    arbiter,          // Arbiter address (or address(0))
    1 ether,          // Amount
    block.timestamp + 7 days,  // Deadline (0 = none)
    500,              // Arbiter fee: 500 = 5%
    "Logo design"     // Description
);

// Then fund separately
escrow.fund{value: 1 ether}(id);
```

### Create and Fund (One Transaction)

```solidity
// Create and fund in one tx
uint256 id = escrow.createAndFund{value: 1 ether}(
    seller,
    arbiter,
    block.timestamp + 7 days,
    500,
    "Logo design"
);
```

### Seller Confirms Delivery

```solidity
// Seller marks work as delivered
escrow.confirmDelivery(id);
```

### Buyer Releases Funds

```solidity
// Buyer satisfied - release funds to seller
escrow.release(id);
```

### Dispute Flow

```solidity
// Either party can dispute
escrow.dispute(id);

// Arbiter resolves with percentage to buyer (0-100)
// Example: 30% to buyer, 70% to seller (minus arbiter fee)
escrow.resolve(id, 30);
```

### Refund Options

```solidity
// Seller voluntarily refunds
escrow.refund(id);

// OR: Buyer claims refund after deadline (no-arbiter agreements only)
escrow.claimRefund(id);
```

## Deployment

### Constructor

No constructor arguments needed.

### Deploy

```bash
forge create src/Escrow.sol:Escrow \
  --rpc-url $RPC_URL \
  --private-key $PRIVATE_KEY
```

## Contract Functions

### Creation

| Function | Description |
|----------|-------------|
| `createAgreement(...)` | Create new escrow agreement |
| `createAndFund{value}(...)` | Create and fund in one transaction |

### Actions

| Function | Who | Description |
|----------|-----|-------------|
| `fund(id)` | Buyer | Deposit ETH into escrow |
| `confirmDelivery(id)` | Seller | Mark work as delivered |
| `release(id)` | Buyer | Release funds to seller |
| `dispute(id)` | Buyer/Seller | Raise a dispute |
| `resolve(id, buyerShare)` | Arbiter | Split funds (0-100% to buyer) |
| `refund(id)` | Seller | Voluntarily refund buyer |
| `claimRefund(id)` | Buyer | Claim refund after deadline |
| `cancel(id)` | Buyer | Cancel unfunded agreement |

### Views

| Function | Description |
|----------|-------------|
| `getAgreement(id)` | Get full agreement details |
| `isActive(id)` | Check if escrow is active |
| `isOverdue(id)` | Check if deadline passed |

## Arbiter Mechanics

### Fee Structure

- Arbiter fee is specified in basis points (100 = 1%, max 5000 = 50%)
- Fee is only charged when arbiter resolves a dispute
- Normal releases (buyer satisfaction) pay no arbiter fee

### Resolution

When resolving, arbiter specifies `buyerShare` (0-100):
- `buyerShare = 100` → Full refund to buyer (minus arbiter fee)
- `buyerShare = 0` → Full payment to seller (minus arbiter fee)
- `buyerShare = 50` → 50/50 split (minus arbiter fee)

Example with 1 ETH escrow and 5% arbiter fee:
- Arbiter resolves with `buyerShare = 60`
- Arbiter receives: 0.05 ETH (5%)
- Buyer receives: 0.57 ETH (60% of 0.95)
- Seller receives: 0.38 ETH (40% of 0.95)

## No-Arbiter Mode

For simple agreements without disputes:

```solidity
// Create with no arbiter
uint256 id = escrow.createAndFund{value: 1 ether}(
    seller,
    address(0),       // No arbiter
    block.timestamp + 7 days,
    0,                // No fee
    "Simple job"
);
```

In no-arbiter mode:
- Disputes are disabled
- Buyer can auto-claim refund after deadline passes
- Either party can still complete normally

## Gas Estimates

| Operation | Gas |
|-----------|-----|
| Create Agreement | ~145,000 |
| Create and Fund | ~175,000 |
| Fund | ~80,000 |
| Confirm Delivery | ~30,000 |
| Release | ~35,000 |
| Dispute | ~30,000 |
| Resolve | ~50,000 |
| Refund | ~35,000 |

## Security

- **No admin functions** - Fully permissionless
- **Stateless per-agreement** - Each agreement independent
- **Pull over push** - Payments initiated by recipient action
- **No upgrades** - Immutable contract logic
- **Clear state machine** - Explicit state transitions only

## Integration Example

```solidity
contract FreelanceMarketplace {
    Escrow public escrow;
    
    function createJob(
        address freelancer,
        address arbiter,
        uint256 deadline,
        string calldata description
    ) external payable returns (uint256 jobId) {
        return escrow.createAndFund{value: msg.value}(
            freelancer,
            arbiter,
            deadline,
            300, // 3% arbiter fee
            description
        );
    }
    
    function approveWork(uint256 jobId) external {
        escrow.release(jobId);
    }
}
```

## Development

### Build

```bash
forge build
```

### Test

```bash
forge test
```

### Test with gas report

```bash
forge test --gas-report
```

## License

MIT

---

Built by [Dragon Bot Z](https://github.com/dragon-bot-z) 🐉
