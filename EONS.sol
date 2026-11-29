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
 * - Reserved refund liabilities protected from owner withdrawals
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
    // OWNER DATA
    // =============================================================

    address private _owner;

    address public pendingOwner;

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

    // =============================================================
    // GLOBAL CIRCUIT BREAKER
    // =============================================================

    uint256 public circuitBreakerThreshold;

    uint256 public circuitBreakerWindow;

    uint256 public circuitBreakerLimit;

    bool public circuitBreakerTripped;

    mapping(address => uint256) private _cbWindowStart;

    mapping(address => uint256) private _cbWindowSpent;

    address public lastCircuitBreakerSender;

    event CircuitBreakerTriggered(
        address indexed from,
        address indexed to,
        uint256 amount
    );

    event CircuitBreakerThresholdUpdated(
        uint256 oldThreshold,
        uint256 newThreshold
    );

    event CircuitBreakerLimitUpdated(
        uint256 oldLimit,
        uint256 newLimit
    );

    event CircuitBreakerWindowUpdated(
        uint256 oldWindow,
        uint256 newWindow
    );

    event CircuitBreakerReset();

    event CircuitBreakerWalletWindowReset(address indexed account);

    function setCircuitBreaker(
        uint256 threshold,
        uint256 window,
        uint256 limit
    ) external onlyOwner {
        emit CircuitBreakerThresholdUpdated(
            circuitBreakerThreshold,
            threshold
        );

        emit CircuitBreakerWindowUpdated(
            circuitBreakerWindow,
            window
        );

        emit CircuitBreakerLimitUpdated(
            circuitBreakerLimit,
            limit
        );

        circuitBreakerThreshold = threshold;
        circuitBreakerWindow = window;
        circuitBreakerLimit = limit;
    }

    function resetCircuitBreaker() external onlyOwner {
        if (!circuitBreakerTripped) {
            revert CancelTransaction();
        }

        address offender = lastCircuitBreakerSender;

        if (offender != address(0)) {
            _cbWindowStart[offender] = 0;
            _cbWindowSpent[offender] = 0;
        }

        lastCircuitBreakerSender = address(0);

        circuitBreakerTripped = false;

        emit CircuitBreakerReset();
    }

    function resetCircuitBreakerWalletWindow(
        address account
    ) external onlyOwner {
        if (account == address(0)) revert CancelTransaction();

        _cbWindowStart[account] = 0;
        _cbWindowSpent[account] = 0;

        emit CircuitBreakerWalletWindowReset(account);
    }

    function circuitBreakerUsage(address account)
        external
        view
        returns (
            uint256 windowStart,
            uint256 spent
        )
    {
        return (
            _cbWindowStart[account],
            _cbWindowSpent[account]
        );
    }

    function _enforceCircuitBreaker(
        address from,
        address to,
        uint256 amount
    ) internal returns (bool) {
        if (
            circuitBreakerThreshold > 0 &&
            amount >= circuitBreakerThreshold
        ) {
            _tripCircuitBreaker(from, to, amount);
            return false;
        }

        if (
            circuitBreakerLimit > 0 &&
            circuitBreakerWindow > 0
        ) {
            uint256 windowStart = _cbWindowStart[from];

            uint256 currentTime = block.timestamp;

            if (
                windowStart == 0 ||
                currentTime >= windowStart + circuitBreakerWindow
            ) {
                _cbWindowStart[from] = currentTime;
                _cbWindowSpent[from] = 0;
            }

            uint256 newSpent =
                _cbWindowSpent[from] + amount;

            if (newSpent > circuitBreakerLimit) {
                _tripCircuitBreaker(from, to, amount);
                return false;
            }

            _cbWindowSpent[from] = newSpent;
        }

        return true;
    }

    function _tripCircuitBreaker(
        address from,
        address to,
        uint256 amount
    ) internal {
        circuitBreakerTripped = true;

        lastCircuitBreakerSender = from;

        if (!paused) {
            paused = true;
            emit Paused(msg.sender);
        }

        emit CircuitBreakerTriggered(from, to, amount);
    }

    // =============================================================
    // CUSTOM ACTION REGISTRY
    // =============================================================

    mapping(bytes32 => bool) private _actions;

    mapping(bytes32 => string) private _actionNames;

    event ActionRegistered(
        bytes32 indexed actionId,
        string actionName
    );

    event ActionRemoved(bytes32 indexed actionId);

    function registerAction(bytes32 actionId)
        external
        onlyOwner
    {
        _registerAction(actionId, "");
    }

    function registerAction(
        bytes32 actionId,
        string calldata actionName
    ) external onlyOwner {
        _registerAction(actionId, actionName);
    }

    function _registerAction(
        bytes32 actionId,
        string memory actionName
    ) internal {
        if (actionId == bytes32(0)) {
            revert CancelTransaction();
        }

        if (_actions[actionId]) {
            revert CancelTransaction();
        }

        _actions[actionId] = true;

        _actionNames[actionId] = actionName;

        emit ActionRegistered(actionId, actionName);
    }

    function removeAction(bytes32 actionId) external onlyOwner {
        if (!_actions[actionId]) {
            revert CancelTransaction();
        }

        _actions[actionId] = false;

        delete _actionNames[actionId];

        emit ActionRemoved(actionId);
    }

    function isActionRegistered(bytes32 actionId)
        external
        view
        returns (bool)
    {
        return _actions[actionId];
    }

    function getActionName(bytes32 actionId)
        external
        view
        returns (string memory)
    {
        return _actionNames[actionId];
    }

    // =============================================================
    // PURCHASE CONFIGURATION / HISTORY
    // =============================================================

    address public usdcToken;

    uint8 public usdcDecimals;

    address public nativeUsdPriceFeed;

    uint8 public nativeUsdFeedDecimals;

    uint256 public nativePriceMaxAge;

    struct PurchaseRecord {
        address buyer;
        address paymentAsset;
        uint256 eonsAmount;
        uint256 paymentAmount;
        uint256 timestamp;
    }

    PurchaseRecord[] private _purchases;

    mapping(address => uint256[]) private _purchasesByBuyer;

    event USDCConfigured(address indexed token, uint8 decimals);

    event NativePriceFeedConfigured(
        address indexed feed,
        uint8 decimals,
        uint256 maxAge
    );

    event EONSPurchased(
        address indexed buyer,
        address indexed paymentAsset,
        uint256 eonsAmount,
        uint256 paymentAmount,
        uint256 indexed purchaseId
    );

    event SalesInventoryDeposited(uint256 amount);

    event SalesInventoryWithdrawn(
        address indexed recipient,
        uint256 amount
    );

    event USDCProceedsWithdrawn(
        address indexed recipient,
        uint256 amount
    );

    event NativeProceedsWithdrawn(
        address indexed recipient,
        uint256 amount
    );

    // =============================================================
    // REFUND ACCOUNTING
    // =============================================================

    mapping(address => uint256) public pendingNativeRefunds;

    mapping(address => uint256) public pendingUSDCRefunds;

    uint256 public totalNativeRefunds;

    uint256 public totalUSDCRefunds;

    event RefundCredited(
        address indexed buyer,
        address indexed paymentAsset,
        uint256 amount
    );

    event RefundClaimed(
        address indexed buyer,
        address indexed paymentAsset,
        uint256 amount
    );

    // =============================================================
    // CONSTRUCTOR
    // =============================================================

    constructor() {
        address initialOwner = msg.sender;

        _owner = initialOwner;

        _totalSupply = TOTAL_SUPPLY;

        uint256 ownerAllocation =
            TOTAL_SUPPLY - INITIAL_SALES_INVENTORY;

        _balances[initialOwner] = ownerAllocation;

        _balances[address(this)] = INITIAL_SALES_INVENTORY;

        emit OwnershipTransferred(address(0), initialOwner);

        emit Transfer(address(0), initialOwner, ownerAllocation);

        emit Transfer(
            address(0),
            address(this),
            INITIAL_SALES_INVENTORY
        );
    }

    // =============================================================
    // TOKEN FUNCTIONS
    // =============================================================

    function burn(uint256 amount)
        external
        notBlockedCaller
        notPaused
        returns (bool)
    {
        if (_balances[msg.sender] < amount) {
            revert CancelTransaction();
        }

        unchecked {
            _balances[msg.sender] -= amount;
            _totalSupply -= amount;
            burnedAmount[msg.sender] += amount;
        }

        emit Burn(msg.sender, amount);

        emit Transfer(msg.sender, address(0), amount);

        return true;
    }

    function name() external pure returns (string memory) {
        return "EONS";
    }

    function symbol() external pure returns (string memory) {
        return "E";
    }

    function decimals() external pure returns (uint8) {
        return 18;
    }

    function totalSupply() external view returns (uint256) {
        return _totalSupply;
    }

    function circulatingSupply() external view returns (uint256) {
        return _totalSupply - _balances[address(this)];
    }

    function balanceOf(address account)
        external
        view
        returns (uint256)
    {
        return _balances[account];
    }

    function isHolder(address account)
        external
        view
        returns (bool)
    {
        return _balances[account] > 0;
    }

    function allowance(
        address tokenOwner,
        address spender
    ) external view returns (uint256) {
        return _allowances[tokenOwner][spender];
    }

    function transfer(address to, uint256 amount)
        external
        automaticBotThrottle
        notPaused
        returns (bool)
    {
        return _transfer(msg.sender, to, amount);
    }

    function approve(address spender, uint256 amount)
        external
        notBlockedCaller
        notPaused
        returns (bool)
    {
        if (spender == address(0)) {
            revert CancelTransaction();
        }

        _allowances[msg.sender][spender] = amount;

        emit Approval(msg.sender, spender, amount);

        return true;
    }

    function increaseAllowance(
        address spender,
        uint256 addedValue
    ) external notBlockedCaller notPaused returns (bool) {
        if (spender == address(0)) {
            revert CancelTransaction();
        }

        uint256 newAllowance =
            _allowances[msg.sender][spender] + addedValue;

        _allowances[msg.sender][spender] = newAllowance;

        emit Approval(msg.sender, spender, newAllowance);

        return true;
    }

    function decreaseAllowance(
        address spender,
        uint256 subtractedValue
    ) external notBlockedCaller notPaused returns (bool) {
        if (spender == address(0)) {
            revert CancelTransaction();
        }

        uint256 currentAllowance =
            _allowances[msg.sender][spender];

        if (currentAllowance < subtractedValue) {
            revert CancelTransaction();
        }

        uint256 newAllowance;

        unchecked {
            newAllowance = currentAllowance - subtractedValue;
        }

        _allowances[msg.sender][spender] = newAllowance;

        emit Approval(msg.sender, spender, newAllowance);

        return true;
    }

    function transferFrom(
        address from,
        address to,
        uint256 amount
    )
        external
        notBlockedCaller
        automaticBotThrottle
        notPaused
        returns (bool)
    {
        uint256 currentAllowance =
            _allowances[from][msg.sender];

        if (currentAllowance < amount) {
            revert CancelTransaction();
        }

        bool transferred = _transfer(from, to, amount);

        if (!transferred) return false;

        unchecked {
            _allowances[from][msg.sender] =
                currentAllowance - amount;
        }

        emit Approval(
            from,
            msg.sender,
            _allowances[from][msg.sender]
        );

        return true;
    }

    function _transfer(
        address from,
        address to,
        uint256 amount
    ) internal returns (bool) {
        if (from == address(0)) revert CancelTransaction();

        if (to == address(0)) revert CancelTransaction();

        if (_blocked[from] || _blocked[to]) {
            revert CancelTransaction();
        }

        if (circuitBreakerEnabled[from]) {
            revert CancelTransaction();
        }

        if (_balances[from] < amount) {
            revert CancelTransaction();
        }

        if (!_enforceCircuitBreaker(from, to, amount)) {
            return false;
        }

        unchecked {
            _balances[from] -= amount;
            _balances[to] += amount;
        }

        emit Transfer(from, to, amount);

        return true;
    }

    // =============================================================
    // PURCHASE CONFIGURATION
    // =============================================================

    function configureUSDC(address token) external onlyOwner {
        if (token == address(0)) {
            revert CancelTransaction();
        }

        try IETS1(token).decimals() returns (
            uint8 tokenDecimals
        ) {
            if (
                tokenDecimals == 0 ||
                tokenDecimals > 18
            ) {
                revert CancelTransaction();
            }

            usdcToken = token;

            usdcDecimals = tokenDecimals;

            emit USDCConfigured(token, tokenDecimals);

        } catch {
            revert CancelTransaction();
        }
    }

    function configureNativePriceFeed(
        address feed,
        uint256 maxAge
    ) external onlyOwner {
        if (feed == address(0) || maxAge == 0) {
            revert CancelTransaction();
        }

        try IETS1PriceFeed(feed).decimals() returns (
            uint8 feedDecimals
        ) {
            if (feedDecimals > 18) {
                revert CancelTransaction();
            }

            nativeUsdPriceFeed = feed;

            nativeUsdFeedDecimals = feedDecimals;

            nativePriceMaxAge = maxAge;

            emit NativePriceFeedConfigured(
                feed,
                feedDecimals,
                maxAge
            );

        } catch {
            revert CancelTransaction();
        }
    }

    function usdcCostForEons(uint256 eonsAmount)
        public
        view
        returns (uint256)
    {
        if (usdcToken == address(0)) {
            revert CancelTransaction();
        }

        uint256 scale = 10 ** uint256(usdcDecimals);

        uint256 numerator =
            eonsAmount * USDC_PRICE_PER_EONS * scale;

        return (
            numerator + TOKEN_UNIT - 1
        ) / TOKEN_UNIT;
    }

    function quoteNativeForEons(uint256 eonsAmount)
        public
        view
        returns (uint256)
    {
        if (nativeUsdPriceFeed == address(0)) {
            revert CancelTransaction();
        }

        uint256 usdcCost = usdcCostForEons(eonsAmount);

        (
            uint80 roundId,
            int256 answer,
            ,
            uint256 updatedAt,
            uint80 answeredInRound
        ) = IETS1PriceFeed(nativeUsdPriceFeed).latestRoundData();

        if (answer <= 0) revert CancelTransaction();

        if (
            updatedAt == 0 ||
            updatedAt > block.timestamp
        ) {
            revert CancelTransaction();
        }

        if (
            block.timestamp - updatedAt >
            nativePriceMaxAge
        ) {
            revert CancelTransaction();
        }

        if (answeredInRound < roundId) {
            revert CancelTransaction();
        }

        uint256 exponent =
            uint256(nativeUsdFeedDecimals) +
            18 -
            uint256(usdcDecimals);

        uint256 numerator =
            usdcCost * (10 ** exponent);

        uint256 price = uint256(answer);

        return (numerator + price - 1) / price;
    }

    function salesInventory() public view returns (uint256) {
        return _balances[address(this)];
    }

    function depositSalesInventory(uint256 amount)
        external
        notBlockedCaller
        automaticBotThrottle
        notPaused
        returns (bool)
    {
        if (amount == 0) revert CancelTransaction();

        bool moved = _transfer(
            msg.sender,
            address(this),
            amount
        );

        if (moved) {
            emit SalesInventoryDeposited(amount);
        }

        return moved;
    }

    function withdrawSalesInventory(
        uint256 amount,
        address recipient
    )
        external
        onlyOwner
        notPaused
        returns (bool)
    {
        if (
            recipient == address(0) ||
            amount == 0
        ) {
            revert CancelTransaction();
        }

        bool moved = _transfer(
            address(this),
            recipient,
            amount
        );

        if (moved) {
            emit SalesInventoryWithdrawn(recipient, amount);
        }

        return moved;
    }

    // =============================================================
    // OWNER PROCEEDS WITHDRAWALS
    // =============================================================

    function withdrawNativeProceeds(uint256 amount)
        external
        onlyOwner
        nonReentrant
        returns (bool)
    {
        if (amount == 0) {
            revert CancelTransaction();
        }

        uint256 balance = address(this).balance;

        if (balance < totalNativeRefunds) {
            revert CancelTransaction();
        }

        uint256 availableProceeds =
            balance - totalNativeRefunds;

        if (amount > availableProceeds) {
            revert CancelTransaction();
        }

        _sendNative(payable(_owner), amount);

        emit NativeProceedsWithdrawn(_owner, amount);

        return true;
    }

    function withdrawUSDCProceeds(uint256 amount)
        external
        onlyOwner
        nonReentrant
        returns (bool)
    {
        if (
            amount == 0 ||
            usdcToken == address(0)
        ) {
            revert CancelTransaction();
        }

        uint256 balance =
            IETS1(usdcToken).balanceOf(address(this));

        if (balance < totalUSDCRefunds) {
            revert CancelTransaction();
        }

        uint256 availableProceeds =
            balance - totalUSDCRefunds;

        if (amount > availableProceeds) {
            revert CancelTransaction();
        }

        _safeTokenTransfer(usdcToken, _owner, amount);

        emit USDCProceedsWithdrawn(_owner, amount);

        return true;
    }

    // =============================================================
    // OTHER PURCHASE REFUND ALLOCATION
    // =============================================================

    // The owner records refunds for other purchases.
    // Successfully delivered EONS purchases cannot be refunded here.

    function recordOtherPurchaseRefund(
        address buyer,
        address paymentAsset,
        uint256 amount
    ) external onlyOwner {
        if (
            buyer == address(0) ||
            amount == 0
        ) {
            revert CancelTransaction();
        }

        if (paymentAsset == address(0)) {
            uint256 balance = address(this).balance;

            if (balance < totalNativeRefunds) {
                revert CancelTransaction();
            }

            uint256 available =
                balance - totalNativeRefunds;

            if (amount > available) {
                revert CancelTransaction();
            }

            pendingNativeRefunds[buyer] += amount;

            totalNativeRefunds += amount;

        } else if (paymentAsset == usdcToken) {
            if (usdcToken == address(0)) {
                revert CancelTransaction();
            }

            uint256 balance =
                IETS1(usdcToken).balanceOf(address(this));

            if (balance < totalUSDCRefunds) {
                revert CancelTransaction();
            }

            uint256 available =
                balance - totalUSDCRefunds;

            if (amount > available) {
                revert CancelTransaction();
            }

            pendingUSDCRefunds[buyer] += amount;

            totalUSDCRefunds += amount;

        } else {
            revert CancelTransaction();
        }

        emit RefundCredited(
            buyer,
            paymentAsset,
            amount
        );
    }

    // =============================================================
    // NATIVE REFUND CLAIM
    // =============================================================

    // Claims remain available while the contract is paused.

    function claimNativeRefund()
        external
        nonReentrant
        returns (bool)
    {
        uint256 amount =
            pendingNativeRefunds[msg.sender];

        if (amount == 0) {
            revert CancelTransaction();
        }

        pendingNativeRefunds[msg.sender] = 0;

        totalNativeRefunds -= amount;

        _sendNative(payable(msg.sender), amount);

        emit RefundClaimed(
            msg.sender,
            address(0),
            amount
        );

        return true;
    }

    // =============================================================
    // USDC REFUND CLAIM
    // =============================================================

    function claimUSDCRefund()
        external
        nonReentrant
        returns (bool)
    {
        if (usdcToken == address(0)) {
            revert CancelTransaction();
        }

        uint256 amount =
            pendingUSDCRefunds[msg.sender];

        if (amount == 0) {
            revert CancelTransaction();
        }

        pendingUSDCRefunds[msg.sender] = 0;

        totalUSDCRefunds -= amount;

        _safeTokenTransfer(
            usdcToken,
            msg.sender,
            amount
        );

        emit RefundClaimed(
            msg.sender,
            usdcToken,
            amount
        );

        return true;
    }

    // =============================================================
    // EONS PURCHASE WITH USDC
    // =============================================================

    function buyWithUSDC(uint256 eonsAmount)
        external
        notBlockedCaller
        automaticBotThrottle
        notPaused
        nonReentrant
        returns (bool)
    {
        if (circuitBreakerEnabled[msg.sender]) {
            revert CancelTransaction();
        }

        if (
            eonsAmount == 0 ||
            usdcToken == address(0)
        ) {
            revert CancelTransaction();
        }

        uint256 paymentAmount =
            usdcCostForEons(eonsAmount);

        if (_balances[address(this)] < eonsAmount) {
            revert CancelTransaction();
        }

        // No payment is collected if token delivery is blocked.

        if (
            !_transfer(
                address(this),
                msg.sender,
                eonsAmount
            )
        ) {
            return false;
        }

        uint256 balanceBefore =
            IETS1(usdcToken).balanceOf(address(this));

        _safeTokenTransferFrom(
            usdcToken,
            msg.sender,
            address(this),
            paymentAmount
        );

        uint256 balanceAfter =
            IETS1(usdcToken).balanceOf(address(this));

        if (
            balanceAfter < balanceBefore ||
            balanceAfter - balanceBefore != paymentAmount
        ) {
            revert CancelTransaction();
        }

        _recordPurchase(
            msg.sender,
            usdcToken,
            eonsAmount,
            paymentAmount
        );

        return true;
    }

    // =============================================================
    // EONS PURCHASE WITH NATIVE CURRENCY
    // =============================================================

    function buyWithNative(
        uint256 eonsAmount,
        uint256 maxNativePayment
    )
        external
        payable
        notBlockedCaller
        automaticBotThrottle
        notPaused
        nonReentrant
        returns (bool)
    {
        if (circuitBreakerEnabled[msg.sender]) {
            revert CancelTransaction();
        }

        if (eonsAmount == 0) {
            revert CancelTransaction();
        }

        if (_balances[address(this)] < eonsAmount) {
            revert CancelTransaction();
        }

        uint256 paymentAmount =
            quoteNativeForEons(eonsAmount);

        if (paymentAmount > maxNativePayment) {
            revert CancelTransaction();
        }

        if (msg.value != paymentAmount) {
            revert CancelTransaction();
        }

        // If delivery is prevented by the global circuit breaker,
        // preserve the automatic pause and reserve the payment
        // for the buyer instead of reverting the transaction.

        if (
            !_transfer(
                address(this),
                msg.sender,
                eonsAmount
            )
        ) {
            pendingNativeRefunds[msg.sender] += msg.value;

            totalNativeRefunds += msg.value;

            emit RefundCredited(
                msg.sender,
                address(0),
                msg.value
            );

            return false;
        }

        // Successful EONS purchases are final and nonrefundable.

        _recordPurchase(
            msg.sender,
            address(0),
            eonsAmount,
            paymentAmount
        );

        return true;
    }

    // =============================================================
    // INTERNAL PAYMENT FUNCTIONS
    // =============================================================

    function _sendNative(
        address payable recipient,
        uint256 amount
    ) internal {
        (bool success, ) =
            recipient.call{value: amount}("");

        if (!success) {
            revert CancelTransaction();
        }
    }

    function _safeTokenTransfer(
        address token,
        address to,
        uint256 amount
    ) internal {
        (bool success, bytes memory data) =
            token.call(
                abi.encodeWithSelector(
                    IETS1.transfer.selector,
                    to,
                    amount
                )
            );

        if (
            !success ||
            (data.length != 0 && !abi.decode(data, (bool)))
        ) {
            revert CancelTransaction();
        }
    }

    function _safeTokenTransferFrom(
        address token,
        address from,
        address to,
        uint256 amount
    ) internal {
        (bool success, bytes memory data) =
            token.call(
                abi.encodeWithSelector(
                    IETS1.transferFrom.selector,
                    from,
                    to,
                    amount
                )
            );

        if (
            !success ||
            (data.length != 0 && !abi.decode(data, (bool)))
        ) {
            revert CancelTransaction();
        }
    }

    // =============================================================
    // PURCHASE HISTORY
    // =============================================================

    function _recordPurchase(
        address buyer,
        address paymentAsset,
        uint256 eonsAmount,
        uint256 paymentAmount
    ) internal {
        uint256 purchaseId = _purchases.length;

        _purchases.push(
            PurchaseRecord(
                buyer,
                paymentAsset,
                eonsAmount,
                paymentAmount,
                block.timestamp
            )
        );

        _purchasesByBuyer[buyer].push(purchaseId);

        emit EONSPurchased(
            buyer,
            paymentAsset,
            eonsAmount,
            paymentAmount,
            purchaseId
        );
    }

    function getPurchaseCount()
        external
        view
        returns (uint256)
    {
        return _purchases.length;
    }

    function getPurchase(uint256 index)
        external
        view
        returns (PurchaseRecord memory)
    {
        if (index >= _purchases.length) {
            revert CancelTransaction();
        }

        return _purchases[index];
    }

    function getPurchasesPaginated(
        uint256 offset,
        uint256 limit
    )
        external
        view
        returns (PurchaseRecord[] memory result)
    {
        if (offset > _purchases.length) {
            revert CancelTransaction();
        }

        uint256 remaining =
            _purchases.length - offset;

        uint256 count =
            limit < remaining ? limit : remaining;

        result = new PurchaseRecord[](count);

        for (uint256 i; i < count;) {
            result[i] = _purchases[offset + i];

            unchecked {
                ++i;
            }
        }
    }

    function getPurchasesForBuyer(address buyer)
        external
        view
        returns (PurchaseRecord[] memory result)
    {
        uint256[] storage indexes =
            _purchasesByBuyer[buyer];

        result = new PurchaseRecord[](indexes.length);

        for (uint256 i; i < indexes.length;) {
            result[i] = _purchases[indexes[i]];

            unchecked {
                ++i;
            }
        }
    }

    function getPurchasesForBuyerPaginated(
        address buyer,
        uint256 offset,
        uint256 limit
    )
        external
        view
        returns (PurchaseRecord[] memory result)
    {
        uint256[] storage indexes =
            _purchasesByBuyer[buyer];

        if (offset > indexes.length) {
            revert CancelTransaction();
        }

        uint256 remaining =
            indexes.length - offset;

        uint256 count =
            limit < remaining ? limit : remaining;

        result = new PurchaseRecord[](count);

        for (uint256 i; i < count;) {
            result[i] =
                _purchases[indexes[offset + i]];

            unchecked {
                ++i;
            }
        }
    }

    // =============================================================
    // OWNER / PAUSE FUNCTIONS
    // =============================================================

    function owner() external view returns (address) {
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

        _owner = msg.sender;

        pendingOwner = address(0);

        emit OwnershipTransferred(
            previousOwner,
            msg.sender
        );
    }

    function renounceOwnership() external onlyOwner {
        if (
            paused ||
            circuitBreakerTripped ||
            pendingOwner != address(0)
        ) {
            revert CancelTransaction();
        }

        address previousOwner = _owner;

        _owner = address(0);

        emit OwnershipTransferred(
            previousOwner,
            address(0)
        );
    }

    function pause() external onlyOwner {
        if (paused) {
            revert CancelTransaction();
        }

        paused = true;

        emit Paused(msg.sender);
    }

    function unpause() external onlyOwner {
        if (
            !paused ||
            circuitBreakerTripped
        ) {
            revert CancelTransaction();
        }

        paused = false;

        emit Unpaused(msg.sender);
    }

    function setContentHash(bytes32 newHash)
        external
        onlyOwner
    {
        emit ContentHashUpdated(
            contentHash,
            newHash
        );

        contentHash = newHash;
    }
}
