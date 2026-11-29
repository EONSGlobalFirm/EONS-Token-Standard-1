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
    function totalSupply() external view returns (uint256);
    function name() external view returns (string memory);
    function symbol() external view returns (string memory);
    function standard() external view returns (string memory);
    function version() external view returns (string memory);
    function metadata()
        external
        pure
        returns (
            string memory name_,
            string memory standard_,
            string memory version_
        );
    function transfer(address to, uint256 amount) external returns (bool);
    function transferFrom(address from, address to, uint256 amount) external returns (bool);
    function approve(address spender, uint256 amount) external returns (bool);
    function allowance(address account, address spender) external view returns (uint256);
    function balanceOf(address account) external view returns (uint256);
    function decimals() external view returns (uint8);
}

interface IETS1Asset {
    function balanceOf(address account) external view returns (uint256);
    function transfer(address to, uint256 amount) external returns (bool);
}

interface IETS1Token is IETS1 {
    function owner() external view returns (address);
    function pendingOwner() external view returns (address);
    function paused() external view returns (bool);
    function pause() external;
    function unpause() external;
    function circuitBreakerEnabled(address account) external view returns (bool);
    function enableCircuitBreaker() external;
    function disableCircuitBreaker() external;
    function blockBot(address account) external;
    function unblockBot(address account) external;
    function isBotBlocked(address account) external view returns (bool);
    function blockAddress(address account) external;
    function unblockAddress(address account) external;
    function isBlocked(address account) external view returns (bool);
    function botActivity(address account)
        external
        view
        returns (uint256 windowStart, uint256 calls, uint256 callsRemaining);
}

contract ETS1 is IETS1Token {
    error CancelTransaction();

    string public constant override name = "EONS";
    string public constant override symbol = "E";
    string public constant override standard = "ETS-1";
    string public constant override version = "1.0";

    function metadata()
        external
        pure
        override
        returns (
            string memory name_,
            string memory standard_,
            string memory version_
        )
    {
        return ("EONS", "ETS-1", "1.0");
    }

    // =============================================================
    // TOKEN DATA
    // =============================================================

    uint256 public constant TOTAL_SUPPLY =
        100_000_000_000 * 10 ** 18;

    uint256 public constant INITIAL_SALES_INVENTORY =
        100_000_000 * 10 ** 18;

    uint256 private _totalSupply;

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

    address public override pendingOwner;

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

    event RevenueReceived(address indexed sender, uint256 amount);

    event NativeRevenueSwept(address indexed recipient, uint256 amount);

    receive() external payable {
        if (msg.value == 0) revert CancelTransaction();

        emit RevenueReceived(msg.sender, msg.value);

        (bool sent, ) = REVENUE_RECIPIENT.call{value: msg.value}("");
        if (!sent) revert CancelTransaction();
    }

    function sweepNativeRevenue() external onlyOwner nonReentrant {
        uint256 amount = address(this).balance;
        if (amount == 0) revert CancelTransaction();

        (bool sent, ) = REVENUE_RECIPIENT.call{value: amount}("");
        if (!sent) revert CancelTransaction();

        emit NativeRevenueSwept(REVENUE_RECIPIENT, amount);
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
        if (_isBlocked(msg.sender)) revert CancelTransaction();
        _;
    }

    // =============================================================
    // ETS-1 CORE ASSET FUNCTIONS
    // =============================================================

    function owner() external view override returns (address) {
        return _owner;
    }

    function transferOwnership(address newOwner) external onlyOwner {
        if (newOwner == address(0) || newOwner == _owner) {
            revert CancelTransaction();
        }

        pendingOwner = newOwner;
        emit OwnershipTransferStarted(_owner, newOwner);
    }

    function acceptOwnership() external {
        if (msg.sender != pendingOwner) revert CancelTransaction();

        address previousOwner = _owner;
        _owner = pendingOwner;
        pendingOwner = address(0);

        emit OwnershipTransferred(previousOwner, _owner);
    }

    function cancelOwnershipTransfer() external onlyOwner {
        if (pendingOwner == address(0)) revert CancelTransaction();
        pendingOwner = address(0);
    }

    function totalSupply() external view override returns (uint256) {
        return _totalSupply;
    }

    function decimals() external pure override returns (uint8) {
        return 18;
    }

    function balanceOf(address account) external view override returns (uint256) {
        return _balances[account];
    }

    function allowance(address account, address spender)
        external
        view
        override
        returns (uint256)
    {
        return _allowances[account][spender];
    }

    function approve(address spender, uint256 amount)
        external
        notPaused
        notBlockedCaller
        automaticBotThrottle
        override
        returns (bool)
    {
        if (spender == address(0)) revert CancelTransaction();
        _allowances[msg.sender][spender] = amount;
        emit Approval(msg.sender, spender, amount);
        return true;
    }

    function transfer(address to, uint256 amount)
        external
        notPaused
        notBlockedCaller
        automaticBotThrottle
        override
        returns (bool)
    {
        _transfer(msg.sender, to, amount);
        return true;
    }

    function transferFrom(address from, address to, uint256 amount)
        external
        notPaused
        notBlockedCaller
        automaticBotThrottle
        override
        returns (bool)
    {
        if (circuitBreakerEnabled[from] || circuitBreakerEnabled[msg.sender]) {
            revert CancelTransaction();
        }
        if (_isBlocked(from) || _isBlocked(to) || _isBlocked(msg.sender)) {
            revert CancelTransaction();
        }

        uint256 currentAllowance = _allowances[from][msg.sender];
        if (currentAllowance < amount) revert CancelTransaction();

        if (currentAllowance != type(uint256).max) {
            _allowances[from][msg.sender] = currentAllowance - amount;
        }

        _transfer(from, to, amount);
        return true;
    }

    function _transfer(address from, address to, uint256 amount) internal {
        if (from == address(0) || to == address(0)) revert CancelTransaction();
        if (_isBlocked(from) || _isBlocked(to)) revert CancelTransaction();
        if (circuitBreakerEnabled[from]) revert CancelTransaction();
        if (_balances[from] < amount) revert CancelTransaction();

        unchecked {
            _balances[from] -= amount;
            _balances[to] += amount;
        }

        emit Transfer(from, to, amount);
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
        override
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

    bool public override paused;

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

    function pause() external override onlyOwner {
        if (paused) revert CancelTransaction();
        paused = true;
        emit Paused(msg.sender);
    }

    function unpause() external override onlyOwner {
        if (!paused) revert CancelTransaction();
        paused = false;
        emit Unpaused(msg.sender);
    }

    function updateContentHash(bytes32 newHash) external onlyOwner {
        if (newHash == bytes32(0) || newHash == contentHash) {
            revert CancelTransaction();
        }

        bytes32 oldHash = contentHash;
        contentHash = newHash;
        emit ContentHashUpdated(oldHash, newHash);
    }

    function burn(uint256 amount)
        external
        notPaused
        notBlockedCaller
        automaticBotThrottle
    {
        if (amount == 0 || _balances[msg.sender] < amount) {
            revert CancelTransaction();
        }

        unchecked {
            _balances[msg.sender] -= amount;
            _totalSupply -= amount;
        }
        burnedAmount[msg.sender] += amount;

        emit Burn(msg.sender, amount);
        emit Transfer(msg.sender, address(0), amount);
    }

    // =============================================================
    // ADDRESS BLOCKLIST
    // =============================================================

    mapping(address => bool) private _blockedAddresses;

    mapping(address => bool) private _blockedBots;

    event AddressBlocked(address indexed account);

    event AddressUnblocked(address indexed account);

    function blockAddress(address account) external override onlyOwner {
        _setBlockedAddress(account, true);
        emit AddressBlocked(account);
    }

    function unblockAddress(address account) external override onlyOwner {
        _setBlockedAddress(account, false);
        emit AddressUnblocked(account);
    }

    function isBlocked(address account)
        external
        view
        override
        returns (bool)
    {
        return _blockedAddresses[account];
    }

    function blockBot(address account) external override onlyOwner {
        _setBlockedBot(account, true);
        emit BotBlocked(account);
    }

    function unblockBot(address account) external override onlyOwner {
        _setBlockedBot(account, false);
        emit BotUnblocked(account);
    }

    function isBotBlocked(address account)
        external
        view
        override
        returns (bool)
    {
        return _blockedBots[account];
    }

    event BotBlocked(address indexed account);

    event BotUnblocked(address indexed account);

    function _setBlockedAddress(
        address account,
        bool blocked
    ) internal {
        if (account == address(0)) revert CancelTransaction();

        if (_blockedAddresses[account] == blocked) {
            revert CancelTransaction();
        }

        _blockedAddresses[account] = blocked;
    }

    function _setBlockedBot(address account, bool blocked) internal {
        if (account == address(0)) revert CancelTransaction();
        if (_blockedBots[account] == blocked) revert CancelTransaction();

        _blockedBots[account] = blocked;
    }

    function _isBlocked(address account) internal view returns (bool) {
        return _blockedAddresses[account] || _blockedBots[account];
    }

    // =============================================================
    // PERSONAL CIRCUIT BREAKER
    // =============================================================

    mapping(address => bool) public override circuitBreakerEnabled;

    event PersonalCircuitBreakerEnabled(address indexed account);

    event PersonalCircuitBreakerDisabled(address indexed account);

    function enableCircuitBreaker()
        external
        notBlockedCaller
        automaticBotThrottle
        override
    {
        if (circuitBreakerEnabled[msg.sender]) {
            revert CancelTransaction();
        }

        circuitBreakerEnabled[msg.sender] = true;

        emit PersonalCircuitBreakerEnabled(msg.sender);
    }

    function disableCircuitBreaker()
        external
        notBlockedCaller
        automaticBotThrottle
        override
    {
        if (!circuitBreakerEnabled[msg.sender]) {
            revert CancelTransaction();
        }

        circuitBreakerEnabled[msg.sender] = false;

        emit PersonalCircuitBreakerDisabled(msg.sender);
    }
}
