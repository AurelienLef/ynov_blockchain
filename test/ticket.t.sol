// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {Ticket} from "../src/ticket_blockchain.sol";
import {IPrice, MockPrice} from "../src/IPrice.sol";


contract TicketTest is Test {
    Ticket internal ticket;
    MockPrice internal oracle;

    // Comptes de test
    address internal organizer = address(this);
    address internal alice = makeAddr("alice");
    address internal bob = makeAddr("bob");

    // Paramètres de l'événement
    uint256 internal constant MAX_TICKETS = 3;
    uint256 internal constant PRICE_EUR = 50;
    uint8 internal constant DECIMALS = 8;

    int256 internal constant ETH_PRICE = 2000 * int256(10 ** uint256(DECIMALS));
    uint256 internal constant EXPECTED_PRICE = 0.025 ether;

    function setUp() public {
        oracle = new MockPrice(ETH_PRICE, block.timestamp, block.timestamp, DECIMALS);
        ticket = new Ticket("BilletChain", "BLT", MAX_TICKETS, PRICE_EUR, address(oracle));

        vm.deal(alice, 10 ether);
        vm.deal(bob, 10 ether);
    }

    function test_CurrentPrice_IsCorrect() public view {
        assertEq(ticket.currentPrice(), EXPECTED_PRICE);
    }

    function test_CurrentPrice_RevertsOnInvalidAnswer() public {
        oracle.setAnswer(0, block.timestamp);
        vm.expectRevert(Ticket.StaleOracle.selector);
        ticket.currentPrice();
    }

    function test_CurrentPrice_RevertsOnStaleRound() public {
        oracle.setRound();
        vm.expectRevert(Ticket.StaleOracle.selector);
        ticket.currentPrice();
    }

    function test_BuyTicket_Success() public {
        vm.prank(alice);
        ticket.buyTicket{value: EXPECTED_PRICE}();

        assertEq(ticket.ownerOf(0), alice);
        assertEq(ticket.initialPrice(0), EXPECTED_PRICE);
        assertEq(ticket.nextTicketId(), 1);
        assertEq(ticket.pendingWithdrawals(organizer), EXPECTED_PRICE);
    }

    function test_BuyTicket_RevertsIfUnderpaid() public {
        vm.prank(alice);
        vm.expectRevert(
            abi.encodeWithSelector(Ticket.WrongPayment.selector, EXPECTED_PRICE, EXPECTED_PRICE - 1)
        );
        ticket.buyTicket{value: EXPECTED_PRICE - 1}();
    }

    function test_BuyTicket_RevertsIfOverpaid() public {
        vm.prank(alice);
        vm.expectRevert(
            abi.encodeWithSelector(Ticket.WrongPayment.selector, EXPECTED_PRICE, EXPECTED_PRICE + 1)
        );
        ticket.buyTicket{value: EXPECTED_PRICE + 1}();
    }

    function test_BuyTicket_RevertsWhenSoldOut() public {
        for (uint256 i = 0; i < MAX_TICKETS; i++) {
            vm.prank(alice);
            ticket.buyTicket{value: EXPECTED_PRICE}();
        }

        vm.prank(bob);
        vm.expectRevert(Ticket.SoldOut.selector);
        ticket.buyTicket{value: EXPECTED_PRICE}();
    }

    function test_ListForResale_Success() public {
        _buyAs(alice);

        uint256 resalePrice = EXPECTED_PRICE;
        vm.prank(alice);
        ticket.listForResale(0, resalePrice);

        assertEq(ticket.salePrice(0), resalePrice);
    }

    function test_ListForResale_RevertsIfNotOwner() public {
        _buyAs(alice);
        vm.prank(bob);
        vm.expectRevert(Ticket.NotOwner.selector);
        ticket.listForResale(0, EXPECTED_PRICE);
    }

    function test_ListForResale_RevertsAboveCap() public {
        _buyAs(alice);
        uint256 tooHigh = (EXPECTED_PRICE * 110) / 100 + 1;
        uint256 cap = (EXPECTED_PRICE * 110) / 100;
        vm.prank(alice);
        vm.expectRevert(
            abi.encodeWithSelector(Ticket.PriceTooHigh.selector, cap, tooHigh)
        );
        ticket.listForResale(0, tooHigh);
    }

    function test_ListForResale_AllowsExactlyCap() public {
        _buyAs(alice);
        uint256 cap = (EXPECTED_PRICE * 110) / 100;
        vm.prank(alice);
        ticket.listForResale(0, cap);
        assertEq(ticket.salePrice(0), cap);
    }

    function test_BuyResale_Success() public {
        _buyAs(alice);
        uint256 resalePrice = (EXPECTED_PRICE * 110) / 100;

        vm.startPrank(alice);
        ticket.listForResale(0, resalePrice);
        ticket.approve(address(ticket), 0);
        vm.stopPrank();

        vm.prank(bob);
        ticket.buyResale{value: resalePrice}(0);

        assertEq(ticket.ownerOf(0), bob);
        assertEq(ticket.salePrice(0), 0);
        assertEq(ticket.pendingWithdrawals(alice), resalePrice);
    }

    function test_BuyResale_RevertsIfNotForSale() public {
        _buyAs(alice);
        vm.prank(bob);
        vm.expectRevert(Ticket.NotForSale.selector);
        ticket.buyResale{value: EXPECTED_PRICE}(0);
    }

    function test_BuyResale_RevertsOnWrongPayment() public {
        _buyAs(alice);
        uint256 resalePrice = EXPECTED_PRICE;
        vm.startPrank(alice);
        ticket.listForResale(0, resalePrice);
        ticket.approve(address(ticket), 0);
        vm.stopPrank();

        vm.prank(bob);
        vm.expectRevert(
            abi.encodeWithSelector(Ticket.WrongPayment.selector, resalePrice, resalePrice + 1)
        );
        ticket.buyResale{value: resalePrice + 1}(0);
    }

    function test_Withdraw_Success() public {
        _buyAs(alice);

        uint256 balanceBefore = organizer.balance;
        ticket.withdraw();
        uint256 balanceAfter = organizer.balance;

        assertEq(balanceAfter - balanceBefore, EXPECTED_PRICE);
        assertEq(ticket.pendingWithdrawals(organizer), 0);
    }

    function test_Withdraw_RevertsIfNothing() public {
        vm.prank(bob);
        vm.expectRevert(Ticket.NothingToWithdraw.selector);
        ticket.withdraw();
    }

    function test_CountForSale() public {
        for (uint256 i = 0; i < 3; i++) {
            vm.prank(alice);
            ticket.buyTicket{value: EXPECTED_PRICE}();
        }

        vm.startPrank(alice);
        ticket.listForResale(0, EXPECTED_PRICE);
        ticket.listForResale(2, EXPECTED_PRICE);
        vm.stopPrank();

        uint256[] memory ids = new uint256[](3);
        ids[0] = 0;
        ids[1] = 1;
        ids[2] = 2;
        assertEq(ticket.countForSale(ids), 2);
    }

    function _buyAs(address who) internal {
        vm.prank(who);
        ticket.buyTicket{value: EXPECTED_PRICE}();
    }

    // Le contrat de test reçoit l'ETH du withdraw de l'organisateur
    receive() external payable {}
}
