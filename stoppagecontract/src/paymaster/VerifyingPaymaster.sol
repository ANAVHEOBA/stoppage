// SPDX-License-Identifier: MIT
pragma solidity ^0.8.23;

import "@account-abstraction/contracts/core/BasePaymaster.sol";
import "@account-abstraction/contracts/core/UserOperationLib.sol";
import "@openzeppelin/contracts/utils/cryptography/ECDSA.sol";
import "@openzeppelin/contracts/utils/cryptography/MessageHashUtils.sol";

/**
 * @title VerifyingPaymaster
 * @notice A paymaster that sponsors gas fees based on off-chain signature verification
 * @dev The paymaster owner signs UserOperations off-chain to approve sponsorship
 */
contract VerifyingPaymaster is BasePaymaster {
    using UserOperationLib for PackedUserOperation;

    address public verifyingSigner;

    event SignerChanged(address indexed oldSigner, address indexed newSigner);

    constructor(IEntryPoint _entryPoint, address _verifyingSigner) BasePaymaster(_entryPoint) {
        verifyingSigner = _verifyingSigner;
    }

    /**
     * @notice Update the verifying signer address
     * @param _newSigner The new signer address
     */
    function setVerifyingSigner(address _newSigner) external onlyOwner {
        address oldSigner = verifyingSigner;
        verifyingSigner = _newSigner;
        emit SignerChanged(oldSigner, _newSigner);
    }

    /**
     * @notice Validate the paymaster signature
     * @dev The signature should be over the hash of the UserOperation
     */
    function _validatePaymasterUserOp(
        PackedUserOperation calldata userOp,
        bytes32 userOpHash,
        uint256 maxCost
    ) internal view override returns (bytes memory context, uint256 validationData) {
        (userOpHash, maxCost); // unused

        // Packed v0.7 paymasterAndData format:
        // paymaster address (20 bytes) + verification gas limit (16 bytes)
        // + postOp gas limit (16 bytes) + paymaster data (signature)
        require(
            userOp.paymasterAndData.length >= PAYMASTER_DATA_OFFSET + 65,
            "Invalid paymasterAndData"
        );

        bytes calldata signature = userOp.paymasterAndData[PAYMASTER_DATA_OFFSET:];

        bytes32 hash = keccak256(abi.encode(userOp.sender, userOp.nonce, userOp.callData));
        bytes32 ethSignedHash = MessageHashUtils.toEthSignedMessageHash(hash);
        address recovered = ECDSA.recover(ethSignedHash, signature);

        if (recovered != verifyingSigner) {
            return ("", 1); // validation failed
        }

        return ("", 0); // validation success
    }

    /**
     * @notice Deposit additional funds into the EntryPoint
     */
    function addDeposit() external payable {
        entryPoint.depositTo{value: msg.value}(address(this));
    }

    receive() external payable {
        entryPoint.depositTo{value: msg.value}(address(this));
    }
}
