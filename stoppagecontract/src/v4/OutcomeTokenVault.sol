// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "../access/AccessControl.sol";
import "../guards/SecurityGuards.sol";
import "../interfaces/IConditionalTokens.sol";
import "../utils/ERC1155Holder.sol";
import "./interfaces/IMarketTokenRegistry.sol";
import "./OutcomeShareToken.sol";

contract OutcomeTokenVault is AccessControl, SecurityGuards, ERC1155Holder {
    address public immutable conditionalTokens;
    address public immutable collateralToken;
    address public immutable marketRegistry;

    mapping(bytes32 => mapping(uint256 => address)) private _wrappers;
    mapping(address => bytes32) private _wrapperConditions;
    mapping(address => uint256) private _wrapperOutcomes;
    mapping(address => uint256) private _wrapperTokenIds;

    event WrapperCreated(
        bytes32 indexed conditionId,
        uint256 indexed outcomeIndex,
        uint256 indexed tokenId,
        address wrapper,
        string name,
        string symbol,
        uint8 decimals
    );
    event Wrapped(
        address indexed account,
        bytes32 indexed conditionId,
        uint256 indexed outcomeIndex,
        address wrapper,
        uint256 amount,
        address recipient
    );
    event Unwrapped(
        address indexed account,
        bytes32 indexed conditionId,
        uint256 indexed outcomeIndex,
        address wrapper,
        uint256 amount,
        address recipient
    );

    constructor(address conditionalTokens_, address collateralToken_, address marketRegistry_) {
        require(conditionalTokens_ != address(0), "OutcomeTokenVault: invalid CTF");
        require(collateralToken_ != address(0), "OutcomeTokenVault: invalid collateral");
        require(marketRegistry_ != address(0), "OutcomeTokenVault: invalid registry");

        conditionalTokens = conditionalTokens_;
        collateralToken = collateralToken_;
        marketRegistry = marketRegistry_;
    }

    function createWrapper(
        bytes32 conditionId,
        uint256 outcomeIndex,
        string calldata name,
        string calldata symbol,
        uint8 decimals_
    ) external onlyRole(OPERATOR_ROLE) whenNotPaused nonReentrant returns (address wrapper) {
        require(IMarketTokenRegistry(marketRegistry).marketExists(conditionId), "OutcomeTokenVault: market missing");
        require(_wrappers[conditionId][outcomeIndex] == address(0), "OutcomeTokenVault: wrapper exists");

        uint256 tokenId = _tokenIdFor(conditionId, outcomeIndex);
        wrapper = address(new OutcomeShareToken(name, symbol, decimals_, address(this)));

        _wrappers[conditionId][outcomeIndex] = wrapper;
        _wrapperConditions[wrapper] = conditionId;
        _wrapperOutcomes[wrapper] = outcomeIndex;
        _wrapperTokenIds[wrapper] = tokenId;

        emit WrapperCreated(conditionId, outcomeIndex, tokenId, wrapper, name, symbol, decimals_);
    }

    function wrap(bytes32 conditionId, uint256 outcomeIndex, uint256 amount, address recipient)
        external
        whenNotPaused
        nonReentrant
        nonZeroAmount(amount)
        nonZeroAddress(recipient)
        returns (address wrapper)
    {
        wrapper = _wrappers[conditionId][outcomeIndex];
        require(wrapper != address(0), "OutcomeTokenVault: wrapper missing");

        IConditionalTokens(conditionalTokens).safeTransferFrom(
            msg.sender,
            address(this),
            _wrapperTokenIds[wrapper],
            amount,
            ""
        );

        OutcomeShareToken(wrapper).mint(recipient, amount);

        emit Wrapped(msg.sender, conditionId, outcomeIndex, wrapper, amount, recipient);
    }

    function unwrap(bytes32 conditionId, uint256 outcomeIndex, uint256 amount, address recipient)
        external
        whenNotPaused
        nonReentrant
        nonZeroAmount(amount)
        nonZeroAddress(recipient)
    {
        address wrapper = _wrappers[conditionId][outcomeIndex];
        require(wrapper != address(0), "OutcomeTokenVault: wrapper missing");

        OutcomeShareToken(wrapper).burnFrom(msg.sender, amount);

        IConditionalTokens(conditionalTokens).safeTransferFrom(
            address(this),
            recipient,
            _wrapperTokenIds[wrapper],
            amount,
            ""
        );

        emit Unwrapped(msg.sender, conditionId, outcomeIndex, wrapper, amount, recipient);
    }

    function getWrapper(bytes32 conditionId, uint256 outcomeIndex) external view returns (address wrapper) {
        return _wrappers[conditionId][outcomeIndex];
    }

    function getWrapperDetails(address wrapper)
        external
        view
        returns (bytes32 conditionId, uint256 outcomeIndex, uint256 tokenId)
    {
        return (_wrapperConditions[wrapper], _wrapperOutcomes[wrapper], _wrapperTokenIds[wrapper]);
    }

    function _tokenIdFor(bytes32 conditionId, uint256 outcomeIndex) internal view returns (uint256) {
        uint256[] memory tokenIds = IMarketTokenRegistry(marketRegistry).getTokenIds(conditionId);
        require(outcomeIndex < tokenIds.length, "OutcomeTokenVault: invalid outcome");
        return tokenIds[outcomeIndex];
    }
}
