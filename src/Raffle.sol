// SPDX-License-Identifier: MIT

pragma solidity ^0.8.19;

import {VRFConsumerBaseV2Plus} from "@chainlink/contracts/src/v0.8/vrf/dev/VRFConsumerBaseV2Plus.sol";
import {VRFV2PlusClient} from "@chainlink/contracts/src/v0.8/vrf/dev/libraries/VRFV2PlusClient.sol";

/**
 * @title Raffle
 * @author Samir Ben Bouker
 * @notice This contract is for creating a sample raffle
 * @dev Implements Chainlink VRFv2.5
 *
 * How it works (high level):
 *  1) Users enter by paying `I_ENTRANCE_FEE` while raffle is OPEN.
 *  2) Chainlink Automation periodically calls `checkUpkeep` to see if:
 *      - enough time passed,
 *      - raffle is OPEN,
 *      - there are players,
 *      - contract has ETH balance
 *  3) If upkeep is needed, Automation calls `performUpkeep` which:
 *      - switches state to CALCULATING,
 *      - requests randomness from Chainlink VRF.
 *  4) Chainlink VRF calls `fulfillRandomWords` with random words:
 *      - selects winner,
 *      - resets raffle,
 *      - pays out the entire contract balance to the winner.
 */
contract Raffle is VRFConsumerBaseV2Plus {
    /* Errors */
    /// @notice Reverts when a user tries to enter without paying enough ETH.
    error Raffle__SendMoreToEnterRaffle();
    /// @notice Reverts when paying the winner fails (low-level call failure).
    error Raffle__TransferError();
    /// @notice Reverts when actions require the raffle to be OPEN but it is not.
    error Raffle__NotOpen();
    /// @notice Reverts when performUpkeep is called but upkeep conditions are not met.
    /// @param balance Current contract balance.
    /// @param playerLength Number of players currently in the raffle.
    /// @param raffleState Current raffle state as uint256.
    error Raffle__UpkeepNotNeeded(uint256 balance, uint256 playerLength, uint256 raffleState);

    /* Type declarations */
    /// @notice Raffle lifecycle states.
    /// @dev OPEN: users can enter; CALCULATING: waiting for VRF randomness and picking winner.
    enum RaffleState {
        OPEN, // 0
        CALCULATING // 1
    }

    /* Constants variables */
    /// @notice Number of block confirmations required by VRF before fulfilling.
    uint16 private constant REQUEST_CONFIRMATION = 3;
    /// @notice Number of random words requested from VRF (1 = one winner index).
    uint32 private constant NUM_WORDS = 1;

    /* State variables */

    /// @notice Minimum ETH required to enter the raffle.
    uint256 private immutable I_ENTRANCE_FEE;

    // @dev The duration of the lottery in seconds
    /// @notice Time interval (seconds) between winner selections.
    uint256 private immutable I_INTERVAL;

    /// @notice VRF keyHash / gas lane used to identify the oracle job configuration.
    bytes32 private immutable I_KEY_HASH;

    /// @notice Chainlink VRF subscription ID used to pay for randomness requests.
    uint256 private immutable I_SUBSCRIPTION_ID;

    /// @notice Gas limit for the VRF callback (`fulfillRandomWords`).
    uint32 private immutable I_CALLBACK_GAS_LIMIT;

    /// @notice List of players currently in the raffle.
    address payable[] private sPlayers;

    /// @notice Timestamp of the last raffle execution (used to enforce `I_INTERVAL`).
    uint256 private sLastTimeStamp;

    /// @notice Most recently selected winner.
    address private sRecentWinner;

    /// @notice Current raffle state.
    RaffleState private sRaffleState;

    /* EVENTS */
    /// @notice Emitted when a player successfully enters the raffle.
    event RaffleEntered(address indexed player);
    /// @notice Emitted when a winner is picked and stored.
    event WinnerPicked(address indexed winner);
    /// @notice Emitted when a randomness request is made to Chainlink VRF.
    event RequestedRaffleWinner(uint256 indexed requestId);

    /**
     * @notice Initializes the raffle parameters and VRF consumer base.
     * @dev The VRF coordinator address is passed to `VRFConsumerBaseV2Plus`.
     *
     * @param entranceFee Minimum ETH required to enter.
     * @param interval Duration in seconds between winner selections.
     * @param vrfCoordinator Chainlink VRF Coordinator address for the network.
     * @param gasLane VRF keyHash (gas lane).
     * @param subscriptionId Chainlink VRF subscription ID.
     * @param callbackGasLimit Gas limit for `fulfillRandomWords`.
     */
    constructor(
        uint256 entranceFee,
        uint256 interval,
        address vrfCoordinator,
        bytes32 gasLane,
        uint256 subscriptionId,
        uint32 callbackGasLimit
    ) VRFConsumerBaseV2Plus(vrfCoordinator) {
        I_ENTRANCE_FEE = entranceFee;
        I_INTERVAL = interval;
        I_KEY_HASH = gasLane;
        I_SUBSCRIPTION_ID = subscriptionId;
        I_CALLBACK_GAS_LIMIT = callbackGasLimit;

        // @dev Initialize timer + open the raffle at deployment time.
        sLastTimeStamp = block.timestamp;
        sRaffleState = RaffleState.OPEN;
    }

    /**
     * @notice Enter the raffle by paying at least the entrance fee.
     * @dev Requirements:
     *  - `msg.value >= I_ENTRANCE_FEE`
     *  - raffle state must be OPEN
     *
     * Emits `RaffleEntered` on success.
     */
    function enterRaffle() external payable {
        // require(msg.value >= I_ENTRANCE_FEE, SendMoreToEnterRaffle());
        if (msg.value < I_ENTRANCE_FEE) {
            revert Raffle__SendMoreToEnterRaffle();
        }

        if (sRaffleState != RaffleState.OPEN) {
            revert Raffle__NotOpen();
        }

        // @dev Store entrant and emit event for off-chain indexing.
        sPlayers.push(payable(msg.sender));
        emit RaffleEntered(msg.sender);
    }

    /**
     * @notice Check if upkeep is needed for Chainlink Automation.
     * @dev Chainlink Automation nodes call this off-chain to decide whether to run `performUpkeep`.
     *
     * The following should be true in order for upkeepNeeded to be true:
     *  1. The time interval has passed between raffle runs
     *  2. The lottery is open
     *  3. The contract has ETH
     *  4. Implicitly, your subscription has Link
     *
     * @param checkData Ignored in this implementation (reserved for future extensions).
     * @return upkeepNeeded True if it's time to request randomness and pick a winner.
     * @return performData Ignored in this implementation (reserved for future extensions).
     */
    function checkUpkeep(
        bytes memory /* checkData */
    )
        public
        view
        returns (
            bool upkeepNeeded,
            bytes memory /* perform data */
        )
    {
        // @dev Verify enough time has passed.
        bool timeHasPassed = (block.timestamp - sLastTimeStamp) >= I_INTERVAL;

        // @dev Raffle must be open (not already calculating winner).
        bool isOpen = sRaffleState == RaffleState.OPEN;

        // @dev Must have funds to pay the winner.
        bool hasBalance = address(this).balance > 0;

        // @dev Must have at least one participant.
        bool hasPlayers = sPlayers.length > 0;

        upkeepNeeded = timeHasPassed && isOpen && hasBalance && hasPlayers;
        return (upkeepNeeded, "");
    }

    /**
     * @notice Performs upkeep: requests a random winner from Chainlink VRF.
     * @dev Called by Chainlink Automation when `checkUpkeep` returns true.
     *
     * Requirements:
     *  - `checkUpkeep` must return true (otherwise reverts with `Raffle__UpkeepNotNeeded`)
     *
     * Effects:
     *  - Sets raffle state to CALCULATING
     *  - Requests randomness from VRF Coordinator
     *
     * Emits `RequestedRaffleWinner`.
     *
     * @param performData Ignored in this implementation.
     */
    function performUpkeep(
        bytes calldata /* performData */
    )
        external
    {
        // check to see if enough time has pased
        (bool upkeepNeeded,) = checkUpkeep("");
        if (!upkeepNeeded) {
            revert Raffle__UpkeepNotNeeded(address(this).balance, sPlayers.length, uint256(sRaffleState));
        }

        // @dev Prevent re-entrancy into a new VRF request while one is pending.
        sRaffleState = RaffleState.CALCULATING;

        // Get our random number
        // 1. Request RNG
        // 2. Get RNG
        VRFV2PlusClient.RandomWordsRequest memory request = VRFV2PlusClient.RandomWordsRequest({
            keyHash: I_KEY_HASH,
            subId: I_SUBSCRIPTION_ID,
            requestConfirmations: REQUEST_CONFIRMATION,
            callbackGasLimit: I_CALLBACK_GAS_LIMIT,
            numWords: NUM_WORDS,
            // @dev `nativePayment: false` means the subscription pays in LINK (not native gas token).
            extraArgs: VRFV2PlusClient._argsToBytes(VRFV2PlusClient.ExtraArgsV1({nativePayment: false})) // new parameter
        });

        // @dev Submit request to VRF coordinator; coordinator will later callback fulfillRandomWords.
        uint256 requestId = s_vrfCoordinator.requestRandomWords(request);

        // Redudant emit this event because "requestRandomWords" function emit an Event where this request id its parameter
        // but we do this for make easyly to test it
        emit RequestedRaffleWinner(requestId);
    }

    /**
     * @notice VRF callback that receives randomness and picks a winner.
     * @dev Only callable by the VRF Coordinator through VRFConsumerBaseV2Plus.
     *
     * Effects:
     *  - Picks a winner index using modulo of `randomWords[0]`.
     *  - Stores winner, resets raffle state and players list, updates timestamp.
     *  - Transfers entire contract balance to the winner.
     *
     * Emits `WinnerPicked`.
     *
     * @param requestId VRF request id (unused in this implementation).
     * @param randomWords Array of random words returned by VRF (expects length >= 1).
     */
    function fulfillRandomWords(
        uint256,
        /* requestId */
        uint256[] calldata randomWords
    )
        internal
        override
    {
        // @dev Determine winner uniformly by indexing into players array.
        uint256 indexOfWinner = randomWords[0] % sPlayers.length;
        address payable recentWinner = sPlayers[indexOfWinner];

        // @dev Store winner for external viewing.
        sRecentWinner = recentWinner;

        // reset states
        sRaffleState = RaffleState.OPEN;
        sPlayers = new address payable;
        sLastTimeStamp = block.timestamp;

        emit WinnerPicked(sRecentWinner);

        // @dev Pay out entire pot to the winner.
        (bool successCall,) = recentWinner.call{value: address(this).balance}("");
        if (!successCall) {
            revert Raffle__TransferError();
        }
    }

    /**
     * @notice Getter function
     */

    /**
     * @notice Returns the entrance fee required to enter the raffle.
     * @return Entrance fee in wei.
     */
    function getEntranceFee() external view returns (uint256) {
        return I_ENTRANCE_FEE;
    }

    /**
     * @notice Returns the current raffle state.
     * @return Current `RaffleState` value.
     */
    function getRaffleState() external view returns (RaffleState) {
        return sRaffleState;
    }

    /**
     * @notice Returns the player address at a given index.
     * @param indexOfPlayer Index in the `sPlayers` array.
     * @return Player address at the given index.
     */
    function getPlayer(uint256 indexOfPlayer) external view returns (address) {
        return sPlayers[indexOfPlayer];
    }

    /**
     * @notice Returns the last timestamp when the raffle was executed.
     * @return Last timestamp in seconds.
     */
    function getLastTimeStamp() external view returns (uint256) {
        return sLastTimeStamp;
    }

    /**
     * @notice Returns the most recently selected winner.
     * @return Address of the recent winner.
     */
    function getRecentWinner() external view returns (address) {
        return sRecentWinner;
    }
}
