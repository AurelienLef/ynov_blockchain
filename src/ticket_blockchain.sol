// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {IPrice} from "./IPrice.sol";

contract Ticket is ERC721 {
    uint256 private constant WEI_PER_ETH = 1e18;
    uint256 private immutable oracleScale;

    address public immutable organizer;
    uint256 public immutable maxTickets;
    uint256 public immutable priceEur;
    IPrice public immutable priceFeed;

    uint256 public nextTicketId;
    mapping(uint256 => uint256) public initialPrice;
    mapping(uint256 => uint256) public salePrice;
    mapping(address => uint256) public pendingWithdrawals;

    event TicketBought(uint256 indexed ticketId, address indexed buyer, uint256 pricePaid);
    event TicketListed(uint256 indexed ticketId, uint256 price);
    event TicketResold(uint256 indexed ticketId, address indexed from, address indexed to, uint256 price);
    event Withdrawn(address indexed who, uint256 amount);

    // Gestion d'erreurs
    error SoldOut();
    error WrongPayment(uint256 expected, uint256 sent);
    error NotOwner();
    error PriceTooHigh(uint256 max, uint256 asked);
    error NotForSale();
    error NothingToWithdraw();
    error StaleOracle();
    error TransferFailed();

    constructor(
        string memory name_,
        string memory symbol_,
        uint256 maxTickets_,
        uint256 priceEur_,
        address priceFeed_
    ) ERC721(name_, symbol_) {
        organizer = msg.sender;
        maxTickets = maxTickets_;
        priceEur = priceEur_;
        priceFeed = IPrice(priceFeed_);
        oracleScale = 10 ** IPrice(priceFeed_).decimals();
    }

    // Récupère le prix actuel d'un billet neuf, en wei.
    function currentPrice() public view returns (uint256) {
        (
            uint80 roundId,
            int256 answer,
            ,
            uint256 updatedAt,
            uint80 answeredInRound
        ) = priceFeed.latestRoundData();

        if (answer <= 0) revert StaleOracle();
        if (updatedAt == 0) revert StaleOracle();
        if (answeredInRound < roundId) revert StaleOracle();

        return (priceEur * WEI_PER_ETH * oracleScale) / uint256(answer);
    }

    // Vente initiale
    function buyTicket() external payable {
        if (nextTicketId >= maxTickets) revert SoldOut();

        uint256 price = currentPrice();
        if (msg.value != price) revert WrongPayment(price, msg.value);

        uint256 ticketId = nextTicketId;
        nextTicketId++;

        initialPrice[ticketId] = price;
        pendingWithdrawals[organizer] += price;

        _safeMint(msg.sender, ticketId);

        emit TicketBought(ticketId, msg.sender, price);
    }

    // Mise en revente
    function listForResale(uint256 ticketId, uint256 price) external {
        if (ownerOf(ticketId) != msg.sender) revert NotOwner();

        uint256 maxPrice = (initialPrice[ticketId] * 110) / 100;
        if (price > maxPrice) revert PriceTooHigh(maxPrice, price);

        salePrice[ticketId] = price;
        emit TicketListed(ticketId, price);
    }

    // Achat de revente
    function buyResale(uint256 ticketId) external payable {
        uint256 price = salePrice[ticketId];
        if (price == 0) revert NotForSale();
        if (msg.value != price) revert WrongPayment(price, msg.value);

        address seller = ownerOf(ticketId);

        salePrice[ticketId] = 0;
        pendingWithdrawals[seller] += price;

        _safeTransfer(seller, msg.sender, ticketId);

        emit TicketResold(ticketId, seller, msg.sender, price);
    }

    // Retrait (pull payment, anti-réentrance par ordre CEI)
    function withdraw() external {
        uint256 amount = pendingWithdrawals[msg.sender];
        if (amount == 0) revert NothingToWithdraw();

        pendingWithdrawals[msg.sender] = 0;

        (bool ok, ) = payable(msg.sender).call{value: amount}("");
        if (!ok) revert TransferFailed();

        emit Withdrawn(msg.sender, amount);
    }

    // Lecture économe en gas
    function countForSale(uint256[] calldata ticketIds) external view returns (uint256 count) {
        uint256 len = ticketIds.length;
        for (uint256 i; i < len; ++i) {
            if (salePrice[ticketIds[i]] != 0) {
                unchecked { ++count; }
            }
        }
    }
}
