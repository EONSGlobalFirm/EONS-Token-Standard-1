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
 * INITIAL NETWORK: BASE MAINNET
 *
 * FEATURES:
 * - Fixed supply of 100 billion E
 * - Entire supply created during deployment
 * - Initial sales inventory assigned to contract
 * - Fixed initial owner
 * - Fixed revenue recipient
 * - USDC-only purchases
 * - Fixed initial purchase price
 * - Automatic token delivery
 * - Two-step ownership transfer
 * - No additional minting
 * - Emergency global pause
 * - Personal circuit breakers
 * - Address and bot blocklists
 * - Automatic bot throttling
 * - Customizable action registry
 * - Content hash registry
 * - Keccak-256 hashing
 * - Purchase history
 * - Protected administrative functions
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
            string memory,
            string memory,
            string memory
        );

    function transfer(address to, uint256 amount)
        external
        returns (bool);

    function transferFrom(
        address from,
        address to,
        uint256 amount
    ) external returns (bool);

    function approve(address spender, uint256 amount)
        external
        returns (bool);

    function allowance(address account, address spender)
        external
        view
        returns (uint256);

    function balanceOf(address account)
        external
        view
        returns (uint256);

    function decimals() external pure returns (uint8);
}

interface IUSDC {
    function transfer(address to, uint256 amount)
        external
        returns (bool);

    function transferFrom(
        address from,
        address to,
        uint256 amount
    ) external returns (bool);
}

interface IETS1Token is IETS1 {
    function owner() external view returns (address);
    function pendingOwner() external view returns (address);
    function paused() external view returns (bool);

    function pause() external;
    function unpause() external;

    function circuitBreakerEnabled(address account)
        external
        view
        returns (bool);

    function enableCircuitBreaker() external;
    function disableCircuitBreaker() external;

    function blockBot(address account) external;
    function unblockBot(address account) external;

    function isBotBlocked(address account)
        external
        view
        returns (bool);

    function blockAddress(address account) external;
    function unblockAddress(address account) external;

    function isBlocked(address account)
        external
        view
        returns (bool);
}

contract ETS1 is IETS1Token {

    // =============================================================
    // ERRORS
    // =============================================================

    error CancelTransaction();

    // =============================================================
    // TOKEN INFORMATION
    // =============================================================

    string public constant override name = "EONS";
    string public constant override symbol = "E";
    string public constant override standard = "ETS-1";
    string public constant override version = "1.0";

    function metadata()
        external
        pure
        override
        returns (
            string memory,
            string memory,
            string memory
        )
    {
        return ("EONS", "ETS-1", "1.0");
    }

    uint8 public constant TOKEN_DECIMALS = 18;

    uint256 public constant TOTAL_SUPPLY =
        100_000_000_000 * 10**18;

    uint256 public constant INITIAL_SALES_INVENTORY =
        100_000_000 * 10**18;

    uint256 private _totalSupply;

    mapping(address => uint256) private _balances;

    mapping(address => mapping(address => uint256))
        private _allowances;

    mapping(address => uint256) public burnedAmount;

    // =============================================================
    // BASE MAINNET CONFIGURATION
    // =============================================================

    uint256 public constant BASE_CHAIN_ID = 8453;

    address public constant USDC =
        0x833589fCD6eDb6E08f4c7C32D4f71b54bdA02913;

    uint256 public constant USDC_DECIMALS = 6;

    uint256 public constant PRICE_USDC = 2;

    uint256 public constant USDC_UNIT = 1_000_000;

    // =============================================================
    // OWNER AND REVENUE CONFIGURATION
    // =============================================================

    address public constant INITIAL_OWNER =
        0x69eC525Bc385d7a6E0cA22A638Ea9936bc1F0178;

    address public constant REVENUE_RECIPIENT =
        0x0c7FfeC513E2F578f2793B443C1864f8Cea9bF85;

    address private _owner;

    address public override pendingOwner;

    modifier onlyOwner() {
        if (msg.sender != _owner) {
            revert CancelTransaction();
        }
        _;
    }

    modifier notPaused() {
        if (paused) revert CancelTransaction();
        _;
    }

    modifier notBlockedCaller() {
        if (_isBlocked(msg.sender)) {
            revert CancelTransaction();
        }
        _;
    }

    // =============================================================
    // CONSTRUCTOR
    // =============================================================

    constructor() {

        if (block.chainid != BASE_CHAIN_ID) {
            revert CancelTransaction();
        }

        _owner = INITIAL_OWNER;

        uint256 ownerSupply =
            TOTAL_SUPPLY - INITIAL_SALES_INVENTORY;

        _totalSupply = TOTAL_SUPPLY;

        _balances[address(this)] =
            INITIAL_SALES_INVENTORY;

        _balances[INITIAL_OWNER] =
            ownerSupply;

        emit Transfer(
            address(0),
            address(this),
            INITIAL_SALES_INVENTORY
        );

        emit Transfer(
            address(0),
            INITIAL_OWNER,
            ownerSupply
        );
    }

    // =============================================================
    // EVENTS
    // =============================================================

    event Transfer(
        address indexed from,
        address indexed to,
        uint256 value
    );

    event Approval(
        address indexed owner,
        address indexed spender,
        uint256 value
    );

    event Burn(
        address indexed account,
        uint256 amount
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

    event AddressBlocked(address indexed account);

    event AddressUnblocked(address indexed account);

    event BotBlocked(address indexed account);

    event BotUnblocked(address indexed account);

    event PersonalCircuitBreakerEnabled(
        address indexed account
    );

    event PersonalCircuitBreakerDisabled(
        address indexed account
    );

    event GlobalCircuitBreakerTripped(
        address indexed account
    );

    event ContentHashUpdated(
        bytes32 indexed oldHash,
        bytes32 indexed newHash
    );

    event ActionRegistered(bytes32 indexed actionId);

    event ActionRemoved(bytes32 indexed actionId);

    event PurchaseCompleted(
        address indexed buyer,
        uint256 eonsAmount,
        uint256 usdcPaid,
        uint256 timestamp
    );

    event RevenueWithdrawn(
        address indexed recipient,
        uint256 amount
    );

    // =============================================================
    // OWNERSHIP
    // =============================================================

    function owner()
        external
        view
        override
        returns (address)
    {
        return _owner;
    }

    function transferOwnership(address newOwner)
        external
        onlyOwner
    {
        if (
            newOwner == address(0) ||
            newOwner == _owner
        ) {
            revert CancelTransaction();
        }

        pendingOwner = newOwner;

        emit OwnershipTransferStarted(
            _owner,
            newOwner
        );
    }

    function acceptOwnership() external {

        if (msg.sender != pendingOwner) {
            revert CancelTransaction();
        }

        address previousOwner = _owner;

        _owner = pendingOwner;

        pendingOwner = address(0);

        emit OwnershipTransferred(
            previousOwner,
            _owner
        );
    }

    function cancelOwnershipTransfer()
        external
        onlyOwner
    {
        if (pendingOwner == address(0)) {
            revert CancelTransaction();
        }

        pendingOwner = address(0);
    }

    // =============================================================
    // TOKEN INFORMATION
    // =============================================================

    function totalSupply()
        external
        view
        override
        returns (uint256)
    {
        return _totalSupply;
    }

    function decimals()
        external
        pure
        override
        returns (uint8)
    {
        return TOKEN_DECIMALS;
    }

    function balanceOf(address account)
        external
        view
        override
        returns (uint256)
    {
        return _balances[account];
    }

    function allowance(
        address account,
        address spender
    )
        external
        view
        override
        returns (uint256)
    {
        return _allowances[account][spender];
    }

    // =============================================================
    // REENTRANCY PROTECTION
    // =============================================================

    uint256 private _entered = 1;

    modifier nonReentrant() {

        if (_entered != 1) {
            revert CancelTransaction();
        }

        _entered = 2;

        _;

        _entered = 1;
    }

    // =============================================================
    // APPROVAL
    // =============================================================

    function approve(
        address spender,
        uint256 amount
    )
        external
        override
        notPaused
        notBlockedCaller
        automaticBotThrottle
        returns (bool)
    {
        if (
            spender == address(0) ||
            _isBlocked(spender)
        ) {
            revert CancelTransaction();
        }

        _allowances[msg.sender][spender] = amount;

        emit Approval(
            msg.sender,
            spender,
            amount
        );

        return true;
    }

    // =============================================================
    // TRANSFERS
    // =============================================================

    function transfer(
        address to,
        uint256 amount
    )
        external
        override
        notPaused
        notBlockedCaller
        automaticBotThrottle
        returns (bool)
    {
        _transfer(msg.sender, to, amount);

        return true;
    }

    function transferFrom(
        address from,
        address to,
        uint256 amount
    )
        external
        override
        notPaused
        notBlockedCaller
        automaticBotThrottle
        returns (bool)
    {
        if (
            circuitBreakerEnabled[from] ||
            _isBlocked(from) ||
            _isBlocked(to)
        ) {
            revert CancelTransaction();
        }

        uint256 currentAllowance =
            _allowances[from][msg.sender];

        if (currentAllowance < amount) {
            revert CancelTransaction();
        }

        if (currentAllowance != type(uint256).max) {
            _allowances[from][msg.sender] =
                currentAllowance - amount;
        }

        _transfer(from, to, amount);

        return true;
    }

    function _transfer(
        address from,
        address to,
        uint256 amount
    )
        internal
    {
        if (
            from == address(0) ||
            to == address(0) ||
            _isBlocked(from) ||
            _isBlocked(to) ||
            circuitBreakerEnabled[from] ||
            _balances[from] < amount
        ) {
            revert CancelTransaction();
        }

        unchecked {
            _balances[from] -= amount;
            _balances[to] += amount;
        }

        emit Transfer(from, to, amount);
    }

    // =============================================================
    // USDC PURCHASE SYSTEM
    // =============================================================

    struct PurchaseRecord {
        uint256 eonsAmount;
        uint256 usdcPaid;
        uint256 timestamp;
    }

    mapping(address => uint256) public purchaseCount;

    mapping(
        address =>
        mapping(uint256 => PurchaseRecord)
    ) public purchaseHistory;

    function calculateUSDCPrice(
        uint256 eonsAmount
    )
        public
        pure
        returns (uint256)
    {
        if (eonsAmount == 0) {
            revert CancelTransaction();
        }

        uint256 numerator =
            eonsAmount * PRICE_USDC * USDC_UNIT;

        uint256 denominator = 10**18;

        // Round fractional micro-USDC costs upward.

        return (
            numerator + denominator - 1
        ) / denominator;
    }

    function buyWithUSDC(
        uint256 eonsAmount
    )
        external
        notPaused
        notBlockedCaller
        automaticBotThrottle
        nonReentrant
    {
        if (
            eonsAmount == 0 ||
            _balances[address(this)] < eonsAmount
        ) {
            revert CancelTransaction();
        }

        uint256 usdcCost =
            calculateUSDCPrice(eonsAmount);

        // Effects before external interaction.

        _balances[address(this)] -= eonsAmount;

        _balances[msg.sender] += eonsAmount;

        uint256 purchaseNumber =
            purchaseCount[msg.sender];

        purchaseCount[msg.sender] =
            purchaseNumber + 1;

        purchaseHistory[msg.sender][purchaseNumber] =
            PurchaseRecord({
                eonsAmount: eonsAmount,
                usdcPaid: usdcCost,
                timestamp: block.timestamp
            });

        emit Transfer(
            address(this),
            msg.sender,
            eonsAmount
        );

        // Collect USDC.
        // If collection fails, the entire transaction reverts.

        _safeUSDCTransferFrom(
            msg.sender,
            address(this),
            usdcCost
        );

        emit PurchaseCompleted(
            msg.sender,
            eonsAmount,
            usdcCost,
            block.timestamp
        );
    }

    // =============================================================
    // USDC TRANSFER SECURITY
    // =============================================================

    function _safeUSDCTransferFrom(
        address from,
        address to,
        uint256 amount
    )
        internal
    {
        (bool success, bytes memory data) =
            USDC.call(
                abi.encodeWithSelector(
                    IUSDC.transferFrom.selector,
                    from,
                    to,
                    amount
                )
            );

        if (
            !success ||
            (
                data.length != 0 &&
                (
                    data.length != 32 ||
                    !abi.decode(data, (bool))
                )
            )
        ) {
            revert CancelTransaction();
        }
    }

    function _safeUSDCTransfer(
        address to,
        uint256 amount
    )
        internal
    {
        (bool success, bytes memory data) =
            USDC.call(
                abi.encodeWithSelector(
                    IUSDC.transfer.selector,
                    to,
                    amount
                )
            );

        if (
            !success ||
            (
                data.length != 0 &&
                (
                    data.length != 32 ||
                    !abi.decode(data, (bool))
                )
            )
        ) {
            revert CancelTransaction();
        }
    }

    // =============================================================
    // REVENUE WITHDRAWAL
    // =============================================================

    function withdrawUSDC(
        uint256 amount
    )
        external
        onlyOwner
        nonReentrant
    {
        if (amount == 0) {
            revert CancelTransaction();
        }

        _safeUSDCTransfer(
            REVENUE_RECIPIENT,
            amount
        );

        emit RevenueWithdrawn(
            REVENUE_RECIPIENT,
            amount
        );
    }

    function withdrawAllUSDC()
        external
        onlyOwner
        nonReentrant
    {
        uint256 amount =
            _getUSDCBalance();

        if (amount == 0) {
            revert CancelTransaction();
        }

        _safeUSDCTransfer(
            REVENUE_RECIPIENT,
            amount
        );

        emit RevenueWithdrawn(
            REVENUE_RECIPIENT,
            amount
        );
    }

    function _getUSDCBalance()
        internal
        view
        returns (uint256)
    {
        (bool success, bytes memory data) =
            USDC.staticcall(
                abi.encodeWithSignature(
                    "balanceOf(address)",
                    address(this)
                )
            );

        if (!success || data.length != 32) {
            revert CancelTransaction();
        }

        return abi.decode(data, (uint256));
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

    mapping(address => BotActivity)
        private _botActivity;

    modifier automaticBotThrottle() {

        BotActivity storage activity =
            _botActivity[msg.sender];

        if (
            activity.windowStart == 0 ||
            block.timestamp >=
                activity.windowStart + BOT_WINDOW_SECONDS
        ) {
            activity.windowStart = block.timestamp;
            activity.calls = 0;
        }

        if (
            activity.calls >=
            BOT_MAX_CALLS_PER_WINDOW
        ) {
            revert CancelTransaction();
        }

        unchecked {
            ++activity.calls;
        }

        _;

    }

    function botActivity(
        address account
    )
        external
        view
        returns (
            uint256 windowStart,
            uint256 calls,
            uint256 callsRemaining
        )
    {
        BotActivity storage activity =
            _botActivity[account];

        if (
            activity.windowStart == 0 ||
            block.timestamp >=
                activity.windowStart + BOT_WINDOW_SECONDS
        ) {
            return (
                block.timestamp,
                0,
                BOT_MAX_CALLS_PER_WINDOW
            );
        }

        return (
            activity.windowStart,
            activity.calls,
            BOT_MAX_CALLS_PER_WINDOW - activity.calls
        );
    }

    // =============================================================
    // GLOBAL PAUSE / CIRCUIT BREAKER
    // =============================================================

    bool public override paused;

    function pause()
        external
        override
        onlyOwner
    {
        if (paused) revert CancelTransaction();

        paused = true;

        emit Paused(msg.sender);
    }

    function unpause()
        external
        override
        onlyOwner
    {
        if (!paused) revert CancelTransaction();

        paused = false;

        emit Unpaused(msg.sender);
    }

    function tripGlobalCircuitBreaker()
        external
        onlyOwner
    {
        if (paused) revert CancelTransaction();

        paused = true;

        emit GlobalCircuitBreakerTripped(msg.sender);

        emit Paused(msg.sender);
    }

    // =============================================================
    // PERSONAL CIRCUIT BREAKER
    // =============================================================

    mapping(address => bool)
        public override circuitBreakerEnabled;

    function enableCircuitBreaker()
        external
        override
        notBlockedCaller
        automaticBotThrottle
    {
        if (circuitBreakerEnabled[msg.sender]) {
            revert CancelTransaction();
        }

        circuitBreakerEnabled[msg.sender] = true;

        emit PersonalCircuitBreakerEnabled(msg.sender);
    }

    function disableCircuitBreaker()
        external
        override
        notBlockedCaller
        automaticBotThrottle
    {
        if (!circuitBreakerEnabled[msg.sender]) {
            revert CancelTransaction();
        }

        circuitBreakerEnabled[msg.sender] = false;

        emit PersonalCircuitBreakerDisabled(msg.sender);
    }

    // =============================================================
    // ADDRESS BLOCKLIST
    // =============================================================

    mapping(address => bool) private _blockedAddresses;

    mapping(address => bool) private _blockedBots;

    function blockAddress(
        address account
    )
        external
        override
        onlyOwner
    {
        if (
            account == address(0) ||
            _blockedAddresses[account]
        ) {
            revert CancelTransaction();
        }

        _blockedAddresses[account] = true;

        emit AddressBlocked(account);
    }

    function unblockAddress(
        address account
    )
        external
        override
        onlyOwner
    {
        if (!_blockedAddresses[account]) {
            revert CancelTransaction();
        }

        _blockedAddresses[account] = false;

        emit AddressUnblocked(account);
    }

    function isBlocked(
        address account
    )
        external
        view
        override
        returns (bool)
    {
        return _isBlocked(account);
    }

    function blockBot(
        address account
    )
        external
        override
        onlyOwner
    {
        if (
            account == address(0) ||
            _blockedBots[account]
        ) {
            revert CancelTransaction();
        }

        _blockedBots[account] = true;

        emit BotBlocked(account);
    }

    function unblockBot(
        address account
    )
        external
        override
        onlyOwner
    {
        if (!_blockedBots[account]) {
            revert CancelTransaction();
        }

        _blockedBots[account] = false;

        emit BotUnblocked(account);
    }

    function isBotBlocked(
        address account
    )
        external
        view
        override
        returns (bool)
    {
        return _blockedBots[account];
    }

    function _isBlocked(
        address account
    )
        internal
        view
        returns (bool)
    {
        return (
            _blockedAddresses[account] ||
            _blockedBots[account]
        );
    }

    // =============================================================
    // BURNING
    // =============================================================

    function burn(
        uint256 amount
    )
        external
        notPaused
        notBlockedCaller
        automaticBotThrottle
    {
        if (
            amount == 0 ||
            _balances[msg.sender] < amount
        ) {
            revert CancelTransaction();
        }

        unchecked {
            _balances[msg.sender] -= amount;
            _totalSupply -= amount;
        }

        burnedAmount[msg.sender] += amount;

        emit Burn(msg.sender, amount);

        emit Transfer(
            msg.sender,
            address(0),
            amount
        );
    }

    // =============================================================
    // CONTENT HASH REGISTRY
    // =============================================================

    bytes32 public contentHash;

    function setContentHash(
        bytes32 newHash
    )
        external
        onlyOwner
    {
        if (
            newHash == bytes32(0) ||
            newHash == contentHash
        ) {
            revert CancelTransaction();
        }

        bytes32 oldHash = contentHash;

        contentHash = newHash;

        emit ContentHashUpdated(
            oldHash,
            newHash
        );
    }

    // =============================================================
    // CORE1 KECCAK-256
    // =============================================================

    function CORE1(
        bytes calldata value
    )
        external
        pure
        returns (bytes32)
    {
        return keccak256(value);
    }

    // =============================================================
    // CUSTOMIZABLE ACTION REGISTRY
    // =============================================================

    mapping(bytes32 => bool) public registeredActions;

    function registerAction(
        bytes32 actionId
    )
        external
        onlyOwner
    {
        if (
            actionId == bytes32(0) ||
            registeredActions[actionId]
        ) {
            revert CancelTransaction();
        }

        registeredActions[actionId] = true;

        emit ActionRegistered(actionId);
    }

    function removeAction(
        bytes32 actionId
    )
        external
        onlyOwner
    {
        if (!registeredActions[actionId]) {
            revert CancelTransaction();
        }

        registeredActions[actionId] = false;

        emit ActionRemoved(actionId);
    }

    // =============================================================
    // REJECT NATIVE CURRENCY PAYMENTS
    // =============================================================

    receive() external payable {
        revert CancelTransaction();
    }

    fallback() external payable {
        revert CancelTransaction();
    }
}
