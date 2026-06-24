// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

interface IPrice {
    function decimals() external view returns (uint8);
    function latestRoundData() 
        external view returns (
            uint80 roundId,
            int256 answer,
            uint256 startedAt,
            uint256 updatedAt,
            uint80 answeredInRound
        );
}

contract MockPrice is IPrice {
    uint80 private _roundId;
    int256 private _answer;
    uint256 private _startedAt;
    uint256 private _updatedAt;
    uint80 private _answeredInRound;
    uint8 private _decimals;

    constructor (int256 answer, uint256 startedAt, uint256 updatedAt, uint8 dec) {
        _roundId = 1;
        _answer = answer;
        _startedAt = startedAt;
        _updatedAt = updatedAt;
        _decimals = dec;
        _answeredInRound = 1;
    }

    function setAnswer(int256 answer, uint256 updated) external {
        _roundId += 1;
        _answer = answer;
        _updatedAt = updated;
        _answeredInRound = _roundId;
    }

    function setRound() external { _roundId += 1; }

    function decimals() external view returns (uint8) {
        return _decimals;
    }

    function latestRoundData() external view returns (uint80, int256, uint256, uint256, uint80) {
        return (_roundId, _answer, _startedAt, _updatedAt, _answeredInRound );
    }
}