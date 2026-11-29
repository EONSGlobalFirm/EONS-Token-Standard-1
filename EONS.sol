// SPDX-License-Identifier: MIT
pragma solidity ^0.8.34;

/**
 * @title ETS-1 — EONS Token Standard 1
 * @author Katascha White
 *
 * EONS GLOBAL FIRM CONTRACT
 * Copyright (c) 2026 Katascha White
 * All Rights Reserved
 *
 * FEATURES:
 * - Fixed supply of 100 billion E
 * - Entire supply created during deployment
 * - Initial sales inventory assigned to the contract
 * - Fixed initial contract owner
 * - Separate fixed revenue recipient
 * - Transferable ownership with acceptance
 * - No minting after deployment
 * - Emergency global pause mechanism
 * - Global circuit breaker with automatic pause
 * - Customizable action registry
 * - Automatic bot throttling
 * - EONS purchases are nonrefundable after delivery
 * - Failed native EONS purchases are refundable
 * - Separate refund accounting for other purchases
 * - Buyer-controlled refund claims
 * - Reserved refund liabilities protected from withdrawals
 */

interface IETS1 {
    function transfer(address to, uint256 amount) external returns (bool);
    function transferFrom(address from, address to, uint256 amount) external returns (bool);
    function balanceOf(address account) external view returns (uint256);
    function decimals() external view returns (uint8);
}

interface IETS1PriceFeed {
    function decimals() external view returns (uint8);

    function latestRoundData()
        external
        view
        returns (
            uint80 roundId,
            int256 answer,
            uint256 startedAt,
            uint256 updatedAt,
            uint80 answeredInRound
        );
}

contract ETS1 {
    error CancelTransaction();

    // =============================================================
    // TOKEN DATA
    // =============================================================

    uint256 public constant TOTAL_SUPPLY =
        100_000_000_000 * 10 ** 18;

    uint256 public constant INITIAL_SALES_INVENTORY =
        100_000_000 * 10 ** 18;

    uint256 private _totalSupply;

    uint256 public constant USDC_PRICE_PER_EONS = 2;

    uint256 private constant TOKEN_UNIT = 10 ** 18;

    bytes32 public contentHash;

    mapping(address => uint256) private _balances;

    mapping(address => mapping(address => uint256))
        private _allowances;

    mapping(address => uint256) public burnedAmount;

    // =============================================================
    // OWNER AND REVENUE WALLET CONFIGURATION
    // =============================================================

    address public constant INITIAL_OWNER =
        0x69eC525Bc385d7a6E0cA22A638Ea9936bc1F0178;

    address public constant REVENUE_RECIPIENT =
        0x0c7FfeC513E2F578f2793B443C1864f8Cea9bF85;

    address private _owner;

    address public pendingOwner;

    constructor() {
        _owner = INITIAL_OWNER;

        uint256 ownerSupply =
            TOTAL_SUPPLY - INITIAL_SALES_INVENTORY;

        _totalSupply = TOTAL_SUPPLY;
        _balances[address(this)] = INITIAL_SALES_INVENTORY;
        _balances[INITIAL_OWNER] = ownerSupply;

        emit Transfer(address(0), address(this), INITIAL_SALES_INVENTORY);
        emit Transfer(address(0), INITIAL_OWNER, ownerSupply);
    }

    modifier onlyOwner() {
        if (msg.sender != _owner) revert CancelTransaction();
        _;
    }

    modifier notPaused() {
        if (paused) revert CancelTransaction();
        _;
    }

    modifier notBlockedCaller() {
        if (_blocked[msg.sender]) revert CancelTransaction();
        _;
    }

    // =============================================================
    // AUTOMATIC BOT THROTTLE
    // =============================================================

    uint256 public constant BOT_WINDOW_SECONDS = 60;

    uint256 public constant BOT_MAX_CALLS_PER_WINDOW = 5;

    struct BotActivity {
        uint256 windowStart;
        uint256 calls;
    }

    mapping(address => BotActivity) private _botActivity;

    modifier automaticBotThrottle() {
        BotActivity storage activity = _botActivity[msg.sender];

        if (
            activity.windowStart == 0 ||
            block.timestamp >= activity.windowStart + BOT_WINDOW_SECONDS
        ) {
            activity.windowStart = block.timestamp;
            activity.calls = 0;
        }

        if (activity.calls >= BOT_MAX_CALLS_PER_WINDOW) {
            revert CancelTransaction();
        }

        unchecked {
            ++activity.calls;
        }

        _;
    }

    function botActivity(address account)
        external
        view
        returns (
            uint256 windowStart,
            uint256 calls,
            uint256 callsRemaining
        )
    {
        BotActivity storage activity = _botActivity[account];

        if (
            activity.windowStart == 0 ||
            block.timestamp >= activity.windowStart + BOT_WINDOW_SECONDS
        ) {
            return (
                block.timestamp,
                0,
                BOT_MAX_CALLS_PER_WINDOW
            );
        }

        uint256 remaining;

        unchecked {
            remaining = BOT_MAX_CALLS_PER_WINDOW - activity.calls;
        }

        return (
            activity.windowStart,
            activity.calls,
            remaining
        );
    }

    // =============================================================
    // REENTRANCY PROTECTION
    // =============================================================

    uint256 private _entered = 1;

    modifier nonReentrant() {
        if (_entered != 1) revert CancelTransaction();

        _entered = 2;

        _;

        _entered = 1;
    }

    // =============================================================
    // CONTRACT STATE / EVENTS
    // =============================================================

    bool public paused;

    event Transfer(address indexed from, address indexed to, uint256 value);

    event Burn(address indexed account, uint256 amount);

    event Approval(
        address indexed owner,
        address indexed spender,
        uint256 value
    );

    event OwnershipTransferStarted(
        address indexed currentOwner,
        address indexed pendingOwner
    );

    event OwnershipTransferred(
        address indexed previousOwner,
        address indexed newOwner
    );

    event Paused(address indexed account);

    event Unpaused(address indexed account);

    event ContentHashUpdated(
        bytes32 indexed oldHash,
        bytes32 indexed newHash
    );

    // =============================================================
    // ADDRESS BLOCKLIST
    // =============================================================

    mapping(address => bool) private _blocked;

    event AddressBlocked(address indexed account);

    event AddressUnblocked(address indexed account);

    function blockAddress(address account) external onlyOwner {
        _setAddressBlocked(account, true);
        emit AddressBlocked(account);
    }

    function unblockAddress(address account) external onlyOwner {
        _setAddressBlocked(account, false);
        emit AddressUnblocked(account);
    }

    function isBlocked(address account)
        external
        view
        returns (bool)
    {
        return _blocked[account];
    }

    function blockBot(address account) external onlyOwner {
        _setAddressBlocked(account, true);
        emit AddressBlocked(account);
    }

    function unblockBot(address account) external onlyOwner {
        _setAddressBlocked(account, false);
        emit AddressUnblocked(account);
    }

    function isBotBlocked(address account)
        external
        view
        returns (bool)
    {
        return _blocked[account];
    }

    function _setAddressBlocked(
        address account,
        bool blocked
    ) internal {
        if (account == address(0)) revert CancelTransaction();

        if (_blocked[account] == blocked) {
            revert CancelTransaction();
        }

        _blocked[account] = blocked;
    }

    // =============================================================
    // PERSONAL CIRCUIT BREAKER
    // =============================================================

    mapping(address => bool) public circuitBreakerEnabled;

    event PersonalCircuitBreakerEnabled(address indexed account);

    event PersonalCircuitBreakerDisabled(address indexed account);

    function enableCircuitBreaker() external notBlockedCaller {
        if (circuitBreakerEnabled[msg.sender]) {
            revert CancelTransaction();
        }

        circuitBreakerEnabled[msg.sender] = true;

        emit PersonalCircuitBreakerEnabled(msg.sender);
    }

    function disableCircuitBreaker() external notBlockedCaller {
        if (!circuitBreakerEnabled[msg.sender]) {
            revert CancelTransaction();
        }

        circuitBreakerEnabled[msg.sender] = false;

        emit PersonalCircuitBreakerDisabled(msg.sender);
    }
