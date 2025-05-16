// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title Whimsy: Property Token Admin Interface
interface IPropertyTokenAdmin {
    function getSigner() external view returns (address);
    function callContractsBuyTokensFor(uint256 propertyId, address buyer, uint256 amount) external;
    function supportsInterface(bytes4 interfaceId) external view returns (bool);
    function callContractsPause(uint256 propertyId) external;
    function callContractsUnpause(uint256 propertyId) external;
    function callContractsSetRequireSignatureOnTransfer(uint256 propertyId, bool isOn) external;
    function callContractsSetAdmin(uint256 propertyId, address _admin) external;
    function callContractsToggleTransfers(uint256 propertyId, bool enabled) external;
    function callContractsUpdateSellerAddress(uint256 propertyId, address newSeller) external;
    function callContractsIncreaseSupply(uint256 propertyId, uint256 amount) external;
    function callContractsWithdrawPayment(uint256 propertyId) external;
    function callContractsSetSaleParameters(
        uint256 propertyId,
        uint256 _tokensForSale,
        uint256 _tokenPrice,
        uint256 _targetSellerOwnership
    ) external;
    function callContractsAgreeDisclaimerFor(uint256 propertyId, address buyer) external;
    function callContractsReserveTokensFor(
        uint256 propertyId,
        address buyer,
        uint256 amount
    ) external;
    function callContractsRefundUnagreedBuyer(uint256 propertyId, address buyer) external;
    function callContractsEndSaleEarly(uint256 propertyId) external;
    function callContractsAdminTransfer(
        uint256 propertyId,
        address from,
        address to,
        uint256 amount
    ) external;
    function callContractsWithdrawETH(uint256 propertyId) external;
}