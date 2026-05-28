// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {IConditionalTokens} from "../src/interfaces/IConditionalTokens.sol";
import {IERC20Minimal} from "../src/interfaces/IERC20Minimal.sol";
import {IMarketTokenRegistry} from "../src/v4/interfaces/IMarketTokenRegistry.sol";
import {OutcomeShareToken} from "../src/v4/OutcomeShareToken.sol";
import {OutcomeTokenVault} from "../src/v4/OutcomeTokenVault.sol";

contract VaultMockConditionalTokens is IConditionalTokens {
    mapping(address => mapping(address => bool)) public approvals;
    mapping(address => mapping(uint256 => uint256)) public balances;

    function mint(address account, uint256 id, uint256 amount) external {
        balances[account][id] += amount;
    }

    function prepareCondition(address, bytes32, uint256) external pure {}

    function reportPayouts(bytes32, uint256[] calldata) external pure {}

    function splitPosition(IERC20Minimal, bytes32, bytes32, uint256[] calldata, uint256) external pure {}

    function mergePositions(IERC20Minimal, bytes32, bytes32, uint256[] calldata, uint256) external pure {}

    function redeemPositions(IERC20Minimal, bytes32, bytes32, uint256[] calldata) external pure {}

    function safeTransferFrom(address from, address to, uint256 id, uint256 amount, bytes calldata) external {
        require(from == msg.sender || approvals[from][msg.sender], "VaultMockConditionalTokens: not approved");
        require(balances[from][id] >= amount, "VaultMockConditionalTokens: insufficient balance");

        balances[from][id] -= amount;
        balances[to][id] += amount;
    }

    function setApprovalForAll(address operator, bool approved) external {
        approvals[msg.sender][operator] = approved;
    }

    function balanceOf(address account, uint256 id) external view returns (uint256) {
        return balances[account][id];
    }

    function getConditionId(address oracle, bytes32 questionId, uint256 outcomeSlotCount)
        external
        pure
        returns (bytes32)
    {
        return keccak256(abi.encode(oracle, questionId, outcomeSlotCount));
    }

    function getCollectionId(bytes32 parentCollectionId, bytes32 conditionId, uint256 indexSet)
        external
        pure
        returns (bytes32)
    {
        return keccak256(abi.encode(parentCollectionId, conditionId, indexSet));
    }

    function getPositionId(IERC20Minimal collateralToken, bytes32 collectionId) external pure returns (uint256) {
        return uint256(keccak256(abi.encode(collateralToken, collectionId)));
    }
}

contract VaultMockMarketRegistry is IMarketTokenRegistry {
    mapping(bytes32 => bool) public exists;
    mapping(bytes32 => uint256[]) internal tokenIds;

    function setMarket(bytes32 conditionId, uint256[] memory ids) external {
        exists[conditionId] = true;
        tokenIds[conditionId] = ids;
    }

    function marketExists(bytes32 conditionId) external view returns (bool) {
        return exists[conditionId];
    }

    function getTokenIds(bytes32 conditionId) external view returns (uint256[] memory) {
        return tokenIds[conditionId];
    }
}

contract OutcomeTokenVaultTest is Test {
    OutcomeTokenVault internal vault;
    VaultMockConditionalTokens internal conditionalTokens;
    VaultMockMarketRegistry internal marketRegistry;

    bytes32 internal constant CONDITION_ID = keccak256("group-winner");
    address internal constant ALICE = address(0xA11CE);

    function setUp() public {
        conditionalTokens = new VaultMockConditionalTokens();
        marketRegistry = new VaultMockMarketRegistry();
        vault = new OutcomeTokenVault(address(conditionalTokens), address(0xC011A7E), address(marketRegistry));

        vault.grantRole(vault.OPERATOR_ROLE(), address(this));

        uint256[] memory ids = new uint256[](3);
        ids[0] = 101;
        ids[1] = 202;
        ids[2] = 303;
        marketRegistry.setMarket(CONDITION_ID, ids);
    }

    function testWrapAndUnwrapOutcomeShares() public {
        address wrapper = vault.createWrapper(CONDITION_ID, 1, "Brazil Group Winner", "BRA-GRP", 6);

        conditionalTokens.mint(ALICE, 202, 25e6);

        vm.startPrank(ALICE);
        conditionalTokens.setApprovalForAll(address(vault), true);
        vault.wrap(CONDITION_ID, 1, 10e6, ALICE);
        vm.stopPrank();

        assertEq(OutcomeShareToken(wrapper).balanceOf(ALICE), 10e6);
        assertEq(conditionalTokens.balances(address(vault), 202), 10e6);

        vm.prank(ALICE);
        vault.unwrap(CONDITION_ID, 1, 4e6, ALICE);

        assertEq(OutcomeShareToken(wrapper).balanceOf(ALICE), 6e6);
        assertEq(conditionalTokens.balances(ALICE, 202), 19e6);
        assertEq(conditionalTokens.balances(address(vault), 202), 6e6);
    }
}
