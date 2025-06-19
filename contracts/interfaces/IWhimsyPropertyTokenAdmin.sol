// SPDX-License-Identifier: MIT
// Compatible with OpenZeppelin Contracts ^5.0.0
pragma solidity ^0.8.27;

interface IWhimsyPropertyTokenAdmin {
    function WHIMSY_RECIPIENT_ADDRESS() external view returns (address);
    function WHIMSY_TOKEN_ALLOCATION() external view returns (uint);
    function MIN_SELLER_PERCENT() external view returns (uint);
    function MAX_SELLER_PERCENT() external view returns (uint);
    function MAX_BUYER_PERCENT() external view returns (uint);
    function RESERVATION_TIMEOUT() external view returns (uint);
    function signer() external view returns (address);
    function supportsPropertyCalls() external view returns (bool);
}
