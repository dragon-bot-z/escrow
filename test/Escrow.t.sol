// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test, console2} from "forge-std/Test.sol";
import {Escrow} from "../src/Escrow.sol";

contract EscrowTest is Test {
    Escrow public escrow;

    address buyer = makeAddr("buyer");
    address seller = makeAddr("seller");
    address arbiter = makeAddr("arbiter");
    address rando = makeAddr("rando");

    uint256 constant AMOUNT = 1 ether;
    uint256 constant ARBITER_FEE = 500; // 5%

    function setUp() public {
        escrow = new Escrow();
        vm.deal(buyer, 10 ether);
        vm.deal(seller, 10 ether);
    }

    /*//////////////////////////////////////////////////////////////
                           CREATE AGREEMENT
    //////////////////////////////////////////////////////////////*/

    function test_CreateAgreement() public {
        vm.prank(buyer);
        uint256 id = escrow.createAgreement(seller, arbiter, AMOUNT, 0, ARBITER_FEE, "Test job");

        assertEq(id, 0);
        
        Escrow.Agreement memory a = escrow.getAgreement(id);
        assertEq(a.buyer, buyer);
        assertEq(a.seller, seller);
        assertEq(a.arbiter, arbiter);
        assertEq(a.amount, AMOUNT);
        assertEq(a.arbiterFee, ARBITER_FEE);
        assertEq(uint8(a.state), uint8(Escrow.State.Created));
    }

    function test_CreateAgreement_NoArbiter() public {
        vm.prank(buyer);
        uint256 id = escrow.createAgreement(seller, address(0), AMOUNT, 0, 0, "Simple deal");

        Escrow.Agreement memory a = escrow.getAgreement(id);
        assertEq(a.arbiter, address(0));
        assertEq(a.arbiterFee, 0);
    }

    function test_CreateAgreement_RevertZeroSeller() public {
        vm.prank(buyer);
        vm.expectRevert(Escrow.ZeroAddress.selector);
        escrow.createAgreement(address(0), arbiter, AMOUNT, 0, ARBITER_FEE, "");
    }

    function test_CreateAgreement_RevertZeroAmount() public {
        vm.prank(buyer);
        vm.expectRevert(Escrow.ZeroAmount.selector);
        escrow.createAgreement(seller, arbiter, 0, 0, ARBITER_FEE, "");
    }

    function test_CreateAgreement_RevertHighArbiterFee() public {
        vm.prank(buyer);
        vm.expectRevert(Escrow.InvalidArbiterFee.selector);
        escrow.createAgreement(seller, arbiter, AMOUNT, 0, 5001, "");
    }

    function test_CreateAgreement_RevertFeeWithoutArbiter() public {
        vm.prank(buyer);
        vm.expectRevert(Escrow.InvalidArbiterFee.selector);
        escrow.createAgreement(seller, address(0), AMOUNT, 0, 100, "");
    }

    /*//////////////////////////////////////////////////////////////
                                 FUND
    //////////////////////////////////////////////////////////////*/

    function test_Fund() public {
        vm.prank(buyer);
        uint256 id = escrow.createAgreement(seller, arbiter, AMOUNT, 0, ARBITER_FEE, "Job");

        vm.prank(buyer);
        escrow.fund{value: AMOUNT}(id);

        Escrow.Agreement memory a = escrow.getAgreement(id);
        assertEq(uint8(a.state), uint8(Escrow.State.Funded));
        assertEq(address(escrow).balance, AMOUNT);
    }

    function test_Fund_ExcessRefunded() public {
        vm.prank(buyer);
        uint256 id = escrow.createAgreement(seller, arbiter, AMOUNT, 0, ARBITER_FEE, "Job");

        uint256 balBefore = buyer.balance;
        
        vm.prank(buyer);
        escrow.fund{value: AMOUNT + 0.5 ether}(id);

        // Excess 0.5 ETH refunded
        assertEq(buyer.balance, balBefore - AMOUNT);
        assertEq(address(escrow).balance, AMOUNT);
    }

    function test_Fund_RevertNotBuyer() public {
        vm.prank(buyer);
        uint256 id = escrow.createAgreement(seller, arbiter, AMOUNT, 0, ARBITER_FEE, "Job");

        vm.deal(rando, AMOUNT);
        vm.prank(rando);
        vm.expectRevert(Escrow.NotBuyer.selector);
        escrow.fund{value: AMOUNT}(id);
    }

    function test_Fund_RevertInsufficientPayment() public {
        vm.prank(buyer);
        uint256 id = escrow.createAgreement(seller, arbiter, AMOUNT, 0, ARBITER_FEE, "Job");

        vm.prank(buyer);
        vm.expectRevert(Escrow.InsufficientPayment.selector);
        escrow.fund{value: AMOUNT - 1}(id);
    }

    /*//////////////////////////////////////////////////////////////
                            CREATE AND FUND
    //////////////////////////////////////////////////////////////*/

    function test_CreateAndFund() public {
        vm.prank(buyer);
        uint256 id = escrow.createAndFund{value: AMOUNT}(seller, arbiter, 0, ARBITER_FEE, "Quick deal");

        Escrow.Agreement memory a = escrow.getAgreement(id);
        assertEq(a.buyer, buyer);
        assertEq(a.seller, seller);
        assertEq(a.amount, AMOUNT);
        assertEq(uint8(a.state), uint8(Escrow.State.Funded));
        assertEq(address(escrow).balance, AMOUNT);
    }

    /*//////////////////////////////////////////////////////////////
                              DELIVERY
    //////////////////////////////////////////////////////////////*/

    function test_ConfirmDelivery() public {
        vm.prank(buyer);
        uint256 id = escrow.createAndFund{value: AMOUNT}(seller, arbiter, 0, ARBITER_FEE, "Job");

        vm.prank(seller);
        escrow.confirmDelivery(id);

        Escrow.Agreement memory a = escrow.getAgreement(id);
        assertEq(uint8(a.state), uint8(Escrow.State.Delivered));
    }

    function test_ConfirmDelivery_RevertNotSeller() public {
        vm.prank(buyer);
        uint256 id = escrow.createAndFund{value: AMOUNT}(seller, arbiter, 0, ARBITER_FEE, "Job");

        vm.prank(buyer);
        vm.expectRevert(Escrow.NotSeller.selector);
        escrow.confirmDelivery(id);
    }

    /*//////////////////////////////////////////////////////////////
                               RELEASE
    //////////////////////////////////////////////////////////////*/

    function test_Release_FromFunded() public {
        vm.prank(buyer);
        uint256 id = escrow.createAndFund{value: AMOUNT}(seller, arbiter, 0, ARBITER_FEE, "Job");

        uint256 sellerBefore = seller.balance;

        vm.prank(buyer);
        escrow.release(id);

        assertEq(seller.balance, sellerBefore + AMOUNT);
        assertEq(address(escrow).balance, 0);

        Escrow.Agreement memory a = escrow.getAgreement(id);
        assertEq(uint8(a.state), uint8(Escrow.State.Completed));
    }

    function test_Release_FromDelivered() public {
        vm.prank(buyer);
        uint256 id = escrow.createAndFund{value: AMOUNT}(seller, arbiter, 0, ARBITER_FEE, "Job");

        vm.prank(seller);
        escrow.confirmDelivery(id);

        vm.prank(buyer);
        escrow.release(id);

        Escrow.Agreement memory a = escrow.getAgreement(id);
        assertEq(uint8(a.state), uint8(Escrow.State.Completed));
    }

    function test_Release_RevertNotBuyer() public {
        vm.prank(buyer);
        uint256 id = escrow.createAndFund{value: AMOUNT}(seller, arbiter, 0, ARBITER_FEE, "Job");

        vm.prank(seller);
        vm.expectRevert(Escrow.NotBuyer.selector);
        escrow.release(id);
    }

    /*//////////////////////////////////////////////////////////////
                               DISPUTES
    //////////////////////////////////////////////////////////////*/

    function test_Dispute_ByBuyer() public {
        vm.prank(buyer);
        uint256 id = escrow.createAndFund{value: AMOUNT}(seller, arbiter, 0, ARBITER_FEE, "Job");

        vm.prank(buyer);
        escrow.dispute(id);

        Escrow.Agreement memory a = escrow.getAgreement(id);
        assertEq(uint8(a.state), uint8(Escrow.State.Disputed));
    }

    function test_Dispute_BySeller() public {
        vm.prank(buyer);
        uint256 id = escrow.createAndFund{value: AMOUNT}(seller, arbiter, 0, ARBITER_FEE, "Job");

        vm.prank(seller);
        escrow.dispute(id);

        Escrow.Agreement memory a = escrow.getAgreement(id);
        assertEq(uint8(a.state), uint8(Escrow.State.Disputed));
    }

    function test_Dispute_RevertNoArbiter() public {
        vm.prank(buyer);
        uint256 id = escrow.createAndFund{value: AMOUNT}(seller, address(0), 0, 0, "Job");

        vm.prank(buyer);
        vm.expectRevert(Escrow.NoArbiter.selector);
        escrow.dispute(id);
    }

    function test_Dispute_RevertNotParty() public {
        vm.prank(buyer);
        uint256 id = escrow.createAndFund{value: AMOUNT}(seller, arbiter, 0, ARBITER_FEE, "Job");

        vm.prank(rando);
        vm.expectRevert(Escrow.NotParty.selector);
        escrow.dispute(id);
    }

    /*//////////////////////////////////////////////////////////////
                               RESOLVE
    //////////////////////////////////////////////////////////////*/

    function test_Resolve_FullBuyer() public {
        vm.prank(buyer);
        uint256 id = escrow.createAndFund{value: AMOUNT}(seller, arbiter, 0, ARBITER_FEE, "Job");

        vm.prank(buyer);
        escrow.dispute(id);

        uint256 arbiterBefore = arbiter.balance;
        uint256 buyerBefore = buyer.balance;
        uint256 sellerBefore = seller.balance;

        vm.prank(arbiter);
        escrow.resolve(id, 100); // 100% to buyer

        // 5% to arbiter
        uint256 arbiterAmount = (AMOUNT * 500) / 10000;
        assertEq(arbiter.balance, arbiterBefore + arbiterAmount);
        
        // 95% to buyer
        assertEq(buyer.balance, buyerBefore + (AMOUNT - arbiterAmount));
        assertEq(seller.balance, sellerBefore);
    }

    function test_Resolve_FullSeller() public {
        vm.prank(buyer);
        uint256 id = escrow.createAndFund{value: AMOUNT}(seller, arbiter, 0, ARBITER_FEE, "Job");

        vm.prank(seller);
        escrow.dispute(id);

        uint256 arbiterBefore = arbiter.balance;
        uint256 buyerBefore = buyer.balance;
        uint256 sellerBefore = seller.balance;

        vm.prank(arbiter);
        escrow.resolve(id, 0); // 0% to buyer = 100% to seller

        uint256 arbiterAmount = (AMOUNT * 500) / 10000;
        assertEq(arbiter.balance, arbiterBefore + arbiterAmount);
        assertEq(buyer.balance, buyerBefore);
        assertEq(seller.balance, sellerBefore + (AMOUNT - arbiterAmount));
    }

    function test_Resolve_Split5050() public {
        vm.prank(buyer);
        uint256 id = escrow.createAndFund{value: AMOUNT}(seller, arbiter, 0, ARBITER_FEE, "Job");

        vm.prank(buyer);
        escrow.dispute(id);

        uint256 buyerBefore = buyer.balance;
        uint256 sellerBefore = seller.balance;

        vm.prank(arbiter);
        escrow.resolve(id, 50); // 50/50 split

        uint256 arbiterAmount = (AMOUNT * 500) / 10000;
        uint256 remaining = AMOUNT - arbiterAmount;
        uint256 half = remaining / 2;

        assertEq(buyer.balance, buyerBefore + half);
        assertEq(seller.balance, sellerBefore + (remaining - half));
    }

    function test_Resolve_RevertNotArbiter() public {
        vm.prank(buyer);
        uint256 id = escrow.createAndFund{value: AMOUNT}(seller, arbiter, 0, ARBITER_FEE, "Job");

        vm.prank(buyer);
        escrow.dispute(id);

        vm.prank(buyer);
        vm.expectRevert(Escrow.NotArbiter.selector);
        escrow.resolve(id, 50);
    }

    /*//////////////////////////////////////////////////////////////
                               REFUNDS
    //////////////////////////////////////////////////////////////*/

    function test_Refund_BySeller() public {
        vm.prank(buyer);
        uint256 id = escrow.createAndFund{value: AMOUNT}(seller, arbiter, 0, ARBITER_FEE, "Job");

        uint256 buyerBefore = buyer.balance;

        vm.prank(seller);
        escrow.refund(id);

        assertEq(buyer.balance, buyerBefore + AMOUNT);
        
        Escrow.Agreement memory a = escrow.getAgreement(id);
        assertEq(uint8(a.state), uint8(Escrow.State.Refunded));
    }

    function test_Refund_RevertNotSeller() public {
        vm.prank(buyer);
        uint256 id = escrow.createAndFund{value: AMOUNT}(seller, arbiter, 0, ARBITER_FEE, "Job");

        vm.prank(buyer);
        vm.expectRevert(Escrow.NotSeller.selector);
        escrow.refund(id);
    }

    function test_ClaimRefund_AfterDeadline() public {
        uint256 deadline = block.timestamp + 1 days;

        vm.prank(buyer);
        uint256 id = escrow.createAndFund{value: AMOUNT}(seller, address(0), deadline, 0, "Job");

        // Warp past deadline
        vm.warp(deadline + 1);

        uint256 buyerBefore = buyer.balance;

        vm.prank(buyer);
        escrow.claimRefund(id);

        assertEq(buyer.balance, buyerBefore + AMOUNT);
    }

    function test_ClaimRefund_RevertBeforeDeadline() public {
        uint256 deadline = block.timestamp + 1 days;

        vm.prank(buyer);
        uint256 id = escrow.createAndFund{value: AMOUNT}(seller, address(0), deadline, 0, "Job");

        vm.prank(buyer);
        vm.expectRevert(Escrow.DeadlineNotPassed.selector);
        escrow.claimRefund(id);
    }

    function test_ClaimRefund_RevertWithArbiter() public {
        uint256 deadline = block.timestamp + 1 days;

        vm.prank(buyer);
        uint256 id = escrow.createAndFund{value: AMOUNT}(seller, arbiter, deadline, ARBITER_FEE, "Job");

        vm.warp(deadline + 1);

        vm.prank(buyer);
        vm.expectRevert(Escrow.NoArbiter.selector);
        escrow.claimRefund(id);
    }

    /*//////////////////////////////////////////////////////////////
                             CANCELLATION
    //////////////////////////////////////////////////////////////*/

    function test_Cancel() public {
        vm.prank(buyer);
        uint256 id = escrow.createAgreement(seller, arbiter, AMOUNT, 0, ARBITER_FEE, "Job");

        vm.prank(buyer);
        escrow.cancel(id);

        Escrow.Agreement memory a = escrow.getAgreement(id);
        assertEq(uint8(a.state), uint8(Escrow.State.Cancelled));
    }

    function test_Cancel_RevertIfFunded() public {
        vm.prank(buyer);
        uint256 id = escrow.createAndFund{value: AMOUNT}(seller, arbiter, 0, ARBITER_FEE, "Job");

        vm.prank(buyer);
        vm.expectRevert();
        escrow.cancel(id);
    }

    /*//////////////////////////////////////////////////////////////
                                VIEWS
    //////////////////////////////////////////////////////////////*/

    function test_IsActive() public {
        vm.prank(buyer);
        uint256 id = escrow.createAndFund{value: AMOUNT}(seller, arbiter, 0, ARBITER_FEE, "Job");

        assertTrue(escrow.isActive(id));

        vm.prank(buyer);
        escrow.release(id);

        assertFalse(escrow.isActive(id));
    }

    function test_IsOverdue() public {
        uint256 deadline = block.timestamp + 1 days;

        vm.prank(buyer);
        uint256 id = escrow.createAndFund{value: AMOUNT}(seller, address(0), deadline, 0, "Job");

        assertFalse(escrow.isOverdue(id));

        vm.warp(deadline + 1);

        assertTrue(escrow.isOverdue(id));
    }

    function test_IsOverdue_NoDeadline() public {
        vm.prank(buyer);
        uint256 id = escrow.createAndFund{value: AMOUNT}(seller, address(0), 0, 0, "Job");

        assertFalse(escrow.isOverdue(id));

        vm.warp(block.timestamp + 365 days);

        assertFalse(escrow.isOverdue(id)); // Still false, no deadline
    }

    /*//////////////////////////////////////////////////////////////
                              FUZZ TESTS
    //////////////////////////////////////////////////////////////*/

    function testFuzz_CreateAndFund(uint256 amount) public {
        amount = bound(amount, 1, 100 ether);
        vm.deal(buyer, amount);

        vm.prank(buyer);
        uint256 id = escrow.createAndFund{value: amount}(seller, arbiter, 0, ARBITER_FEE, "Fuzz");

        assertEq(escrow.getAgreement(id).amount, amount);
        assertEq(address(escrow).balance, amount);
    }

    function testFuzz_Resolve(uint256 buyerShare) public {
        buyerShare = bound(buyerShare, 0, 100);

        vm.prank(buyer);
        uint256 id = escrow.createAndFund{value: AMOUNT}(seller, arbiter, 0, ARBITER_FEE, "Fuzz");

        vm.prank(buyer);
        escrow.dispute(id);

        vm.prank(arbiter);
        escrow.resolve(id, buyerShare);

        assertEq(address(escrow).balance, 0);
    }
}
