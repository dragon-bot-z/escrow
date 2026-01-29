// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title Escrow
/// @author Dragon Bot Z
/// @notice Trustless escrow for ETH payments between buyer and seller
/// @dev Supports optional arbiter for dispute resolution
contract Escrow {
    /*//////////////////////////////////////////////////////////////
                                 TYPES
    //////////////////////////////////////////////////////////////*/

    enum State {
        Created,    // Agreement created, awaiting funding
        Funded,     // Buyer deposited funds
        Delivered,  // Seller marked as delivered
        Completed,  // Buyer released funds to seller
        Disputed,   // Either party raised dispute
        Resolved,   // Arbiter resolved dispute
        Refunded,   // Buyer refunded
        Cancelled   // Cancelled before funding
    }

    struct Agreement {
        address buyer;
        address seller;
        address arbiter;        // Optional - address(0) if none
        uint256 amount;
        uint256 deadline;       // Deadline for delivery (0 = no deadline)
        uint256 arbiterFee;     // Basis points (100 = 1%)
        State state;
        string description;
    }

    /*//////////////////////////////////////////////////////////////
                                STORAGE
    //////////////////////////////////////////////////////////////*/

    mapping(uint256 => Agreement) public agreements;
    uint256 public nextId;

    /*//////////////////////////////////////////////////////////////
                                 EVENTS
    //////////////////////////////////////////////////////////////*/

    event AgreementCreated(
        uint256 indexed id,
        address indexed buyer,
        address indexed seller,
        address arbiter,
        uint256 amount,
        uint256 deadline
    );
    event Funded(uint256 indexed id, address indexed buyer, uint256 amount);
    event DeliveryConfirmed(uint256 indexed id, address indexed seller);
    event Released(uint256 indexed id, address indexed seller, uint256 amount);
    event Disputed(uint256 indexed id, address indexed by);
    event Resolved(uint256 indexed id, address indexed arbiter, address recipient, uint256 amount);
    event Refunded(uint256 indexed id, address indexed buyer, uint256 amount);
    event Cancelled(uint256 indexed id);

    /*//////////////////////////////////////////////////////////////
                                 ERRORS
    //////////////////////////////////////////////////////////////*/

    error ZeroAddress();
    error ZeroAmount();
    error InvalidState(State current, State required);
    error NotBuyer();
    error NotSeller();
    error NotArbiter();
    error NotParty();
    error DeadlineNotPassed();
    error DeadlinePassed();
    error InsufficientPayment();
    error TransferFailed();
    error InvalidArbiterFee();
    error NoArbiter();

    /*//////////////////////////////////////////////////////////////
                              CONSTRUCTOR
    //////////////////////////////////////////////////////////////*/

    constructor() {}

    /*//////////////////////////////////////////////////////////////
                            CREATE AGREEMENT
    //////////////////////////////////////////////////////////////*/

    /// @notice Create a new escrow agreement
    /// @param seller Address of the seller
    /// @param arbiter Address of arbiter (address(0) for no arbiter)
    /// @param amount Required payment amount in wei
    /// @param deadline Unix timestamp for delivery deadline (0 for no deadline)
    /// @param arbiterFee Fee for arbiter in basis points (max 5000 = 50%)
    /// @param description Description of the agreement
    /// @return id The agreement ID
    function createAgreement(
        address seller,
        address arbiter,
        uint256 amount,
        uint256 deadline,
        uint256 arbiterFee,
        string calldata description
    ) external returns (uint256 id) {
        if (seller == address(0)) revert ZeroAddress();
        if (amount == 0) revert ZeroAmount();
        if (arbiterFee > 5000) revert InvalidArbiterFee();
        if (arbiter == address(0) && arbiterFee > 0) revert InvalidArbiterFee();

        id = nextId++;

        agreements[id] = Agreement({
            buyer: msg.sender,
            seller: seller,
            arbiter: arbiter,
            amount: amount,
            deadline: deadline,
            arbiterFee: arbiterFee,
            state: State.Created,
            description: description
        });

        emit AgreementCreated(id, msg.sender, seller, arbiter, amount, deadline);
    }

    /*//////////////////////////////////////////////////////////////
                              FUND ESCROW
    //////////////////////////////////////////////////////////////*/

    /// @notice Fund the escrow agreement
    /// @param id Agreement ID
    function fund(uint256 id) external payable {
        Agreement storage a = agreements[id];
        
        if (a.state != State.Created) revert InvalidState(a.state, State.Created);
        if (msg.sender != a.buyer) revert NotBuyer();
        if (msg.value < a.amount) revert InsufficientPayment();

        a.state = State.Funded;

        // Refund excess
        if (msg.value > a.amount) {
            (bool success,) = msg.sender.call{value: msg.value - a.amount}("");
            if (!success) revert TransferFailed();
        }

        emit Funded(id, msg.sender, a.amount);
    }

    /// @notice Create and fund agreement in one transaction
    /// @param seller Address of the seller
    /// @param arbiter Address of arbiter (address(0) for no arbiter)
    /// @param deadline Unix timestamp for delivery deadline (0 for no deadline)
    /// @param arbiterFee Fee for arbiter in basis points (max 5000 = 50%)
    /// @param description Description of the agreement
    /// @return id The agreement ID
    function createAndFund(
        address seller,
        address arbiter,
        uint256 deadline,
        uint256 arbiterFee,
        string calldata description
    ) external payable returns (uint256 id) {
        if (seller == address(0)) revert ZeroAddress();
        if (msg.value == 0) revert ZeroAmount();
        if (arbiterFee > 5000) revert InvalidArbiterFee();
        if (arbiter == address(0) && arbiterFee > 0) revert InvalidArbiterFee();

        id = nextId++;

        agreements[id] = Agreement({
            buyer: msg.sender,
            seller: seller,
            arbiter: arbiter,
            amount: msg.value,
            deadline: deadline,
            arbiterFee: arbiterFee,
            state: State.Funded,
            description: description
        });

        emit AgreementCreated(id, msg.sender, seller, arbiter, msg.value, deadline);
        emit Funded(id, msg.sender, msg.value);
    }

    /*//////////////////////////////////////////////////////////////
                             DELIVERY FLOW
    //////////////////////////////////////////////////////////////*/

    /// @notice Seller confirms delivery
    /// @param id Agreement ID
    function confirmDelivery(uint256 id) external {
        Agreement storage a = agreements[id];
        
        if (a.state != State.Funded) revert InvalidState(a.state, State.Funded);
        if (msg.sender != a.seller) revert NotSeller();

        a.state = State.Delivered;

        emit DeliveryConfirmed(id, msg.sender);
    }

    /// @notice Buyer releases funds to seller
    /// @param id Agreement ID
    function release(uint256 id) external {
        Agreement storage a = agreements[id];
        
        // Can release from Funded or Delivered state
        if (a.state != State.Funded && a.state != State.Delivered) {
            revert InvalidState(a.state, State.Funded);
        }
        if (msg.sender != a.buyer) revert NotBuyer();

        a.state = State.Completed;

        (bool success,) = a.seller.call{value: a.amount}("");
        if (!success) revert TransferFailed();

        emit Released(id, a.seller, a.amount);
    }

    /*//////////////////////////////////////////////////////////////
                               DISPUTES
    //////////////////////////////////////////////////////////////*/

    /// @notice Raise a dispute (buyer or seller)
    /// @param id Agreement ID
    function dispute(uint256 id) external {
        Agreement storage a = agreements[id];
        
        if (a.state != State.Funded && a.state != State.Delivered) {
            revert InvalidState(a.state, State.Funded);
        }
        if (msg.sender != a.buyer && msg.sender != a.seller) revert NotParty();
        if (a.arbiter == address(0)) revert NoArbiter();

        a.state = State.Disputed;

        emit Disputed(id, msg.sender);
    }

    /// @notice Arbiter resolves dispute by splitting funds
    /// @param id Agreement ID
    /// @param buyerShare Percentage to buyer (0-100)
    function resolve(uint256 id, uint256 buyerShare) external {
        Agreement storage a = agreements[id];
        
        if (a.state != State.Disputed) revert InvalidState(a.state, State.Disputed);
        if (msg.sender != a.arbiter) revert NotArbiter();
        if (buyerShare > 100) revert InvalidArbiterFee();

        a.state = State.Resolved;

        uint256 total = a.amount;
        uint256 arbiterAmount = (total * a.arbiterFee) / 10000;
        uint256 remaining = total - arbiterAmount;
        
        uint256 buyerAmount = (remaining * buyerShare) / 100;
        uint256 sellerAmount = remaining - buyerAmount;

        // Pay arbiter fee
        if (arbiterAmount > 0) {
            (bool s1,) = a.arbiter.call{value: arbiterAmount}("");
            if (!s1) revert TransferFailed();
        }

        // Pay buyer
        if (buyerAmount > 0) {
            (bool s2,) = a.buyer.call{value: buyerAmount}("");
            if (!s2) revert TransferFailed();
        }

        // Pay seller
        if (sellerAmount > 0) {
            (bool s3,) = a.seller.call{value: sellerAmount}("");
            if (!s3) revert TransferFailed();
        }

        emit Resolved(id, msg.sender, buyerShare > 50 ? a.buyer : a.seller, remaining);
    }

    /*//////////////////////////////////////////////////////////////
                               REFUNDS
    //////////////////////////////////////////////////////////////*/

    /// @notice Seller voluntarily refunds buyer
    /// @param id Agreement ID
    function refund(uint256 id) external {
        Agreement storage a = agreements[id];
        
        if (a.state != State.Funded && a.state != State.Delivered) {
            revert InvalidState(a.state, State.Funded);
        }
        if (msg.sender != a.seller) revert NotSeller();

        a.state = State.Refunded;

        (bool success,) = a.buyer.call{value: a.amount}("");
        if (!success) revert TransferFailed();

        emit Refunded(id, a.buyer, a.amount);
    }

    /// @notice Buyer claims refund after deadline passed (no arbiter cases)
    /// @param id Agreement ID
    function claimRefund(uint256 id) external {
        Agreement storage a = agreements[id];
        
        if (a.state != State.Funded) revert InvalidState(a.state, State.Funded);
        if (msg.sender != a.buyer) revert NotBuyer();
        if (a.deadline == 0) revert DeadlineNotPassed();
        if (block.timestamp <= a.deadline) revert DeadlineNotPassed();
        // Only if no arbiter, buyer can auto-refund after deadline
        if (a.arbiter != address(0)) revert NoArbiter();

        a.state = State.Refunded;

        (bool success,) = a.buyer.call{value: a.amount}("");
        if (!success) revert TransferFailed();

        emit Refunded(id, a.buyer, a.amount);
    }

    /*//////////////////////////////////////////////////////////////
                              CANCELLATION
    //////////////////////////////////////////////////////////////*/

    /// @notice Cancel unfunded agreement
    /// @param id Agreement ID
    function cancel(uint256 id) external {
        Agreement storage a = agreements[id];
        
        if (a.state != State.Created) revert InvalidState(a.state, State.Created);
        if (msg.sender != a.buyer) revert NotBuyer();

        a.state = State.Cancelled;

        emit Cancelled(id);
    }

    /*//////////////////////////////////////////////////////////////
                                VIEWS
    //////////////////////////////////////////////////////////////*/

    /// @notice Get full agreement details
    /// @param id Agreement ID
    function getAgreement(uint256 id) external view returns (Agreement memory) {
        return agreements[id];
    }

    /// @notice Check if agreement is active (funded but not resolved)
    /// @param id Agreement ID
    function isActive(uint256 id) external view returns (bool) {
        State s = agreements[id].state;
        return s == State.Funded || s == State.Delivered || s == State.Disputed;
    }

    /// @notice Check if deadline has passed
    /// @param id Agreement ID
    function isOverdue(uint256 id) external view returns (bool) {
        Agreement storage a = agreements[id];
        if (a.deadline == 0) return false;
        return block.timestamp > a.deadline;
    }
}
