// SPDX-License-Identifier: MIT
pragma solidity ^0.8.34;

/**
 * @title ETS-1 — EONS Token Standard 1
 * @author Katascha White
 * @email Katascha.white@outlook.com
 *
 * EONS GLOBAL FIRM CONTRACT
 * Copyright (c) 2026 Katascha White
 * All Rights Reserved
 *
 * =====================================================
 * FEATURES
 * =====================================================
 *
 * TOKEN SYSTEM
 * - EONS token name and symbol (EONS / E).
 * - ETS-1 token standard.
 * - 18 decimal places.
 * - 50 billion lifetime minting limit per network.
 * - Separate Polygon and BNB deployments.
 * - Mint-on-purchase distribution.
 * - ERC-20-compatible transfers and approvals.
 * - Token burning and lifetime burn tracking.
 *
 * NETWORK SUPPORT
 * - Polygon PoS.
 * - BNB Smart Chain.
 * - Local Hardhat testing.
 *
 * PURCHASE SYSTEM
 * - Initial sale price of $0.10 USD per EONS.
 * - Native POL and BNB purchases.
 * - Oracle-based native-coin price conversion.
 * - Purchase history and buyer statistics.
 * - Configurable sale price within established limits.
 *
 * AUTOMATIC DEX LIQUIDITY
 * - Automatic liquidity contribution from purchases.
 * - Initial liquidity allocation of 10%.
 * - Maximum liquidity allocation of 20%.
 * - Network-specific DEX configuration.
 * - LP tokens retained by the contract.
 *
 * SECURITY FEATURES
 * - Two-step ownership transfer.
 * - Contract pause and unpause.
 * - Global emergency circuit breaker.
 * - Individual address circuit breakers.
 * - Address blocklist.
 * - Bot blocklist.
 * - Automatic transaction throttling.
 * - Reentrancy protection.
 * - Oracle price and freshness validation.
 * - DEX contract validation.
 * - Router allowance cleanup.
 * - Lifetime minting-cap enforcement.
 *
 * REVENUE MANAGEMENT
 * - Separate revenue-recipient wallet.
 * - Accumulated revenue tracking.
 * - Owner-authorized withdrawals.
 *
 * REGISTRIES AND INTEGRITY
 * - Content hash registration.
 * - Administrative action registry.
 *
 * DASHBOARD SUPPORT
 * - Current token supply and lifetime minting statistics.
 * - Remaining mintable supply.
 * - Purchase history and buyer statistics.
 * - Sale price and liquidity settings.
 * - DEX configuration status.
 * - Pause and circuit-breaker status.
 * - Revenue tracking.
 *
 * IMPORTANT
 * - CORE1 is being developed separately.
 * - No unreviewed experimental cryptography is used
 *   to authorize transactions in this contract.
 * - DEX and oracle addresses must be independently
 *   verified before purchases are enabled.
 */

// =====================================================
// TOKEN INTERFACE
// =====================================================

interface ETS1TokenInterface {
    function totalSupply() external view returns (uint256);

    function balanceOf(address account)
        external
        view
        returns (uint256);

    function transfer(address recipient, uint256 amount)
        external
        returns (bool);

    function allowance(address holder, address spender)
        external
        view
        returns (uint256);

    function approve(address spender, uint256 amount)
        external
        returns (bool);

    function transferFrom(
        address holder,
        address recipient,
        uint256 amount
    ) external returns (bool);
}

// =====================================================
// PRICE FEED INTERFACE
// =====================================================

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

// =====================================================
// DEX ROUTER INTERFACE
// =====================================================

interface IETS1Router {
    function WETH() external view returns (address);

    function addLiquidityETH(
        address token,
        uint256 amountTokenDesired,
        uint256 amountTokenMin,
        uint256 amountETHMin,
        address to,
        uint256 deadline
    )
        external
        payable
        returns (
            uint256 amountToken,
            uint256 amountETH,
            uint256 liquidity
        );
}

// =====================================================
// ETS-1 CONTRACT
// =====================================================

contract ETS1 is ETS1TokenInterface {

    // =================================================
    // NETWORK CONFIGURATION
    // =================================================

    uint256 public constant POLYGON_CHAIN_ID = 137;
    uint256 public constant BNB_CHAIN_ID = 56;
    uint256 public constant LOCAL_TEST_CHAIN_ID = 31337;

    // =================================================
    // TOKEN INFORMATION
    // =================================================

    string public constant name = "EONS";
    string public constant symbol = "E";
    string public constant standard = "ETS-1";
    string public constant version = "1.0";

    uint8 public constant decimals = 18;

    uint256 public constant TOKEN_UNIT = 10 ** 18;

    uint256 public constant NETWORK_MAX_SUPPLY =
        50_000_000_000 * TOKEN_UNIT;

    // Lifetime minted amount is never reduced by burning.

    uint256 public totalMinted;
    uint256 public burnedAmount;

    // =================================================
    // SALE PRICE
    // =================================================

    // USD values use 8 decimal places.
    // Initial price: $0.10.

    uint256 public salePriceUsdE8 = 10_000_000;

    uint256 public constant MIN_PRICE_USD_E8 = 1_000_000;
    uint256 public constant MAX_PRICE_USD_E8 = 1_000_000_000;

    // =================================================
    // OWNER AND REVENUE CONFIGURATION
    // =================================================

    address public constant INITIAL_OWNER =
        0x9198278DA8575373419a8ceA1860fb38E4f84359;

    address public constant INITIAL_REVENUE_RECIPIENT =
        0x9198278DA8575373419a8ceA1860fb38E4f84359;

    address public owner;
    address public pendingOwner;

    address public revenueRecipient =
        INITIAL_REVENUE_RECIPIENT;

    // Informational Bitcoin address only.

    string public constant bitcoinAddress =
        "bc1qu9rl2ct6vyzmak9szfgvldwnm8dqjksw6tl980";

    // =================================================
    // DEX CONFIGURATION
    // =================================================

    address public dexRouter;
    address public wrappedNative;
    address public priceFeed;

    bool public dexConfigured;
    bool public purchasesEnabled;

    uint256 public liquidityBps = 1_000;

    uint256 public constant MAX_LIQUIDITY_BPS = 2_000;
    uint256 public constant BPS_DENOMINATOR = 10_000;

    uint256 public constant MAX_ORACLE_AGE = 1 hours;

    uint256 public pendingRevenue;

    // =================================================
    // TOKEN STORAGE
    // =================================================

    uint256 private _totalSupply;

    mapping(address => uint256) private _balances;

    mapping(address => mapping(address => uint256))
        private _allowances;

    // =================================================
    // SECURITY STORAGE
    // =================================================

    bool public paused;
    bool public globalCircuitBreaker;
    bool private _entered;

    mapping(address => bool) public addressBlocked;
    mapping(address => bool) public botBlocked;
    mapping(address => bool) public personalCircuitBreaker;

    uint256 public constant BOT_WINDOW_SECONDS = 60;
    uint256 public constant BOT_MAX_CALLS_PER_WINDOW = 5;

    struct BotActivity {
        uint256 windowStart;
        uint256 calls;
    }

    mapping(address => BotActivity) public botActivity;

    // =================================================
    // PURCHASE HISTORY
    // =================================================

    mapping(address => uint256) public purchaseCount;
    mapping(address => uint256) public totalPurchased;
    mapping(address => uint256) public purchaseHistory;

    uint256 public totalPurchases;

    // =================================================
    // REGISTRIES
    // =================================================

    mapping(bytes32 => address) public contentHashRegistry;
    mapping(bytes32 => bool) public registeredActions;

    // =================================================
    // EVENTS
    // =================================================

    event Transfer(
        address indexed from,
        address indexed to,
        uint256 value
    );

    event Approval(
        address indexed holder,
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

    event ContractPaused(address indexed account);
    event ContractUnpaused(address indexed account);
    event CircuitBreakerTriggered(address indexed account);

    event AddressBlocked(address indexed account);
    event AddressUnblocked(address indexed account);

    event BotBlocked(address indexed account);
    event BotUnblocked(address indexed account);

    event PurchaseCompleted(
        address indexed buyer,
        uint256 buyerTokens,
        uint256 liquidityTokens,
        uint256 nativeCost
    );

    event TokensBurned(
        address indexed account,
        uint256 amount
    );

    event RevenueWithdrawn(
        address indexed recipient,
        uint256 amount
    );

    event LiquidityAdded(
        uint256 tokenAmount,
        uint256 nativeAmount,
        uint256 liquidityTokens
    );

    event DexConfigured(
        address router,
        address wrappedNative,
        address priceFeed
    );

    event PurchasesEnabled(bool enabled);

    event LiquidityPercentageChanged(uint256 newBps);

    event SalePriceChanged(uint256 newPriceUsdE8);

    event RevenueRecipientChanged(address newRecipient);

    event ContentHashRegistered(
        bytes32 indexed contentHash,
        address indexed registrar
    );

    event ActionRegistered(
        bytes32 indexed action,
        address indexed registrar
    );

    event PersonalCircuitBreakerChanged(
        address indexed account,
        bool enabled
    );

    // =================================================
    // MODIFIERS
    // =================================================

    modifier onlyOwner() {
        require(msg.sender == owner, "ETS1: NOT_OWNER");
        _;
    }

    modifier nonReentrant() {
        require(!_entered, "ETS1: REENTRANCY");

        _entered = true;

        _;

        _entered = false;
    }

    modifier whenNotPaused() {
        require(!paused, "ETS1: PAUSED");

        require(
            !globalCircuitBreaker,
            "ETS1: CIRCUIT_BREAKER"
        );

        _;
    }

    modifier validAccount(address account) {
        require(account != address(0), "ETS1: ZERO_ADDRESS");

        require(
            !addressBlocked[account],
            "ETS1: BLOCKED"
        );

        require(
            !botBlocked[account],
            "ETS1: BOT_BLOCKED"
        );

        _;
    }

    // =================================================
    // CONSTRUCTOR
    // =================================================

    constructor() {
        require(
            block.chainid == POLYGON_CHAIN_ID ||
            block.chainid == BNB_CHAIN_ID ||
            block.chainid == LOCAL_TEST_CHAIN_ID,
            "ETS1: UNSUPPORTED_NETWORK"
        );

        owner = INITIAL_OWNER;

        emit OwnershipTransferred(
            address(0),
            INITIAL_OWNER
        );
    }

    // =================================================
    // ERC-20 FUNCTIONS
    // =================================================

    function totalSupply()
        external
        view
        override
        returns (uint256)
    {
        return _totalSupply;
    }

    function balanceOf(address account)
        external
        view
        override
        returns (uint256)
    {
        return _balances[account];
    }

    function allowance(address holder, address spender)
        external
        view
        override
        returns (uint256)
    {
        return _allowances[holder][spender];
    }

    function transfer(
        address recipient,
        uint256 amount
    )
        external
        override
        whenNotPaused
        validAccount(msg.sender)
        validAccount(recipient)
        returns (bool)
    {
        _transfer(msg.sender, recipient, amount);

        return true;
    }

    function approve(
        address spender,
        uint256 amount
    )
        external
        override
        validAccount(msg.sender)
        validAccount(spender)
        returns (bool)
    {
        _allowances[msg.sender][spender] = amount;

        emit Approval(msg.sender, spender, amount);

        return true;
    }

    function transferFrom(
        address holder,
        address recipient,
        uint256 amount
    )
        external
        override
        whenNotPaused
        validAccount(msg.sender)
        validAccount(holder)
        validAccount(recipient)
        returns (bool)
    {
        uint256 currentAllowance =
            _allowances[holder][msg.sender];

        require(
            currentAllowance >= amount,
            "ETS1: INSUFFICIENT_ALLOWANCE"
        );

        if (currentAllowance != type(uint256).max) {
            _allowances[holder][msg.sender] =
                currentAllowance - amount;

            emit Approval(
                holder,
                msg.sender,
                _allowances[holder][msg.sender]
            );
        }

        _transfer(holder, recipient, amount);

        return true;
    }

    function _transfer(
        address from,
        address to,
        uint256 amount
    ) internal {
        require(from != address(0), "ETS1: ZERO_FROM");
        require(to != address(0), "ETS1: ZERO_TO");

        require(
            !personalCircuitBreaker[from],
            "ETS1: PERSONAL_BREAKER"
        );

        require(
            _balances[from] >= amount,
            "ETS1: INSUFFICIENT_BALANCE"
        );

        _balances[from] -= amount;
        _balances[to] += amount;

        emit Transfer(from, to, amount);
    }

    // =================================================
    // PURCHASE AND AUTOMATIC LIQUIDITY
    // =================================================

    function buyWithNative(
        uint256 eonsAmount,
        uint256 maxNativeCost,
        uint256 minLiquidityTokens,
        uint256 minNativeLiquidity
    )
        external
        payable
        nonReentrant
        whenNotPaused
        validAccount(msg.sender)
    {
        require(
            purchasesEnabled,
            "ETS1: SALES_DISABLED"
        );

        require(
            dexConfigured,
            "ETS1: DEX_NOT_CONFIGURED"
        );

        require(
            eonsAmount > 0,
            "ETS1: ZERO_PURCHASE"
        );

        _checkBotThrottle(msg.sender);

        require(
            !personalCircuitBreaker[msg.sender],
            "ETS1: PERSONAL_BREAKER"
        );

        uint256 nativeCost =
            calculateNativeCost(eonsAmount);

        require(
            nativeCost <= maxNativeCost,
            "ETS1: PRICE_SLIPPAGE"
        );

        require(
            msg.value >= nativeCost,
            "ETS1: INSUFFICIENT_PAYMENT"
        );

        uint256 liquidityTokenAmount = _mulDiv(
            eonsAmount,
            liquidityBps,
            BPS_DENOMINATOR
        );

        uint256 totalTokensToMint =
            eonsAmount + liquidityTokenAmount;

        require(
            totalMinted + totalTokensToMint <=
                NETWORK_MAX_SUPPLY,
            "ETS1: NETWORK_CAP"
        );

        uint256 liquidityNativeAmount = _mulDiv(
            nativeCost,
            liquidityBps,
            BPS_DENOMINATOR
        );

        uint256 revenueAmount =
            nativeCost - liquidityNativeAmount;

        _mint(msg.sender, eonsAmount);

        if (liquidityTokenAmount > 0) {
            require(
                minLiquidityTokens > 0 &&
                minNativeLiquidity > 0,
                "ETS1: SLIPPAGE_LIMITS_REQUIRED"
            );

            _mint(
                address(this),
                liquidityTokenAmount
            );

            _addDexLiquidity(
                liquidityTokenAmount,
                liquidityNativeAmount,
                minLiquidityTokens,
                minNativeLiquidity
            );
        }

        pendingRevenue += revenueAmount;

        purchaseCount[msg.sender] += 1;

        totalPurchased[msg.sender] += eonsAmount;

        purchaseHistory[msg.sender] += eonsAmount;

        totalPurchases += 1;

        uint256 refund = msg.value - nativeCost;

        if (refund > 0) {
            (bool refundSuccess, ) =
                payable(msg.sender).call{value: refund}("");

            require(
                refundSuccess,
                "ETS1: REFUND_FAILED"
            );
        }

        emit PurchaseCompleted(
            msg.sender,
            eonsAmount,
            liquidityTokenAmount,
            nativeCost
        );
    }

    // =================================================
    // DEX LIQUIDITY
    // =================================================

    function _addDexLiquidity(
        uint256 tokenAmount,
        uint256 nativeAmount,
        uint256 minTokenAmount,
        uint256 minNativeAmount
    ) internal {
        require(
            tokenAmount > 0,
            "ETS1: ZERO_LIQUIDITY_TOKENS"
        );

        require(
            nativeAmount > 0,
            "ETS1: ZERO_LIQUIDITY_NATIVE"
        );

        require(
            minTokenAmount > 0 &&
            minNativeAmount > 0,
            "ETS1: INVALID_SLIPPAGE"
        );

        _approveRouter(tokenAmount);

        (
            uint256 amountToken,
            uint256 amountNative,
            uint256 liquidity
        ) = IETS1Router(dexRouter).addLiquidityETH{
            value: nativeAmount
        }(
            address(this),
            tokenAmount,
            minTokenAmount,
            minNativeAmount,
            address(this),
            block.timestamp + 300
        );

        require(
            liquidity > 0,
            "ETS1: NO_LP_TOKENS"
        );

        require(
            amountToken >= minTokenAmount,
            "ETS1: TOKEN_SLIPPAGE"
        );

        require(
            amountNative >= minNativeAmount,
            "ETS1: NATIVE_SLIPPAGE"
        );

        require(
            amountToken <= tokenAmount,
            "ETS1: INVALID_TOKEN_AMOUNT"
        );

        require(
            amountNative <= nativeAmount,
            "ETS1: INVALID_NATIVE_AMOUNT"
        );

        // Clear any remaining router allowance.
        _approveRouter(0);

        uint256 unusedTokens =
            tokenAmount - amountToken;

        if (unusedTokens > 0) {
            _balances[address(this)] -= unusedTokens;

            _balances[address(0)] += unusedTokens;

            _totalSupply -= unusedTokens;

            burnedAmount += unusedTokens;

            emit Transfer(
                address(this),
                address(0),
                unusedTokens
            );

            emit TokensBurned(
                address(this),
                unusedTokens
            );
        }

        uint256 unusedNative =
            nativeAmount - amountNative;

        if (unusedNative > 0) {
            pendingRevenue += unusedNative;
        }

        emit LiquidityAdded(
            amountToken,
            amountNative,
            liquidity
        );
    }

    function _approveRouter(uint256 amount) internal {
        _allowances[address(this)][dexRouter] = amount;

        emit Approval(
            address(this),
            dexRouter,
            amount
        );
    }

    // =================================================
    // ORACLE VALIDATION
    // =================================================

    function _validateOracle() internal view {
        require(
            dexConfigured,
            "ETS1: ORACLE_NOT_CONFIGURED"
        );

        (
            uint80 roundId,
            int256 answer,
            ,
            uint256 updatedAt,
            uint80 answeredInRound
        ) = IETS1PriceFeed(priceFeed).latestRoundData();

        require(
            roundId > 0,
            "ETS1: INVALID_ORACLE_ROUND"
        );

        require(
            answer > 0,
            "ETS1: INVALID_ORACLE_PRICE"
        );

        require(
            updatedAt > 0 &&
            updatedAt <= block.timestamp,
            "ETS1: INVALID_ORACLE_TIME"
        );

        require(
            block.timestamp - updatedAt <= MAX_ORACLE_AGE,
            "ETS1: STALE_ORACLE"
        );

        require(
            answeredInRound >= roundId,
            "ETS1: INVALID_ORACLE_ROUND"
        );

        uint8 feedDecimals =
            IETS1PriceFeed(priceFeed).decimals();

        require(
            feedDecimals <= 18,
            "ETS1: FEED_DECIMALS"
        );
    }

    // =================================================
    // ORACLE PRICE CALCULATION
    // =================================================

    function calculateNativeCost(
        uint256 eonsAmount
    )
        public
        view
        returns (uint256)
    {
        _validateOracle();

        (
            ,
            int256 answer,
            ,
            ,
        ) = IETS1PriceFeed(priceFeed).latestRoundData();

        uint8 feedDecimals =
            IETS1PriceFeed(priceFeed).decimals();

        uint256 answerE8 = uint256(answer);

        if (feedDecimals < 8) {
            uint256 multiplier =
                10 ** (8 - feedDecimals);

            require(
                answerE8 <= type(uint256).max / multiplier,
                "ETS1: PRICE_OVERFLOW"
            );

            answerE8 *= multiplier;
        } else if (feedDecimals > 8) {
            answerE8 /= 10 ** (feedDecimals - 8);
        }

        require(
            answerE8 > 0,
            "ETS1: INVALID_PRICE"
        );

        uint256 usdValueE8 = _mulDivUp(
            eonsAmount,
            salePriceUsdE8,
            TOKEN_UNIT
        );

        // POL and BNB use 18 decimal places.

        return _mulDivUp(
            usdValueE8,
            TOKEN_UNIT,
            answerE8
        );
    }

    // =================================================
    // FULL-PRECISION MATH
    // =================================================

    function _mulDivUp(
        uint256 x,
        uint256 y,
        uint256 denominator
    )
        internal
        pure
        returns (uint256 result)
    {
        require(
            denominator != 0,
            "ETS1: DIVISION_BY_ZERO"
        );

        result = _mulDiv(
            x,
            y,
            denominator
        );

        if (mulmod(x, y, denominator) > 0) {
            require(
                result < type(uint256).max,
                "ETS1: MUL_DIV_OVERFLOW"
            );

            result += 1;
        }
    }

    function _mulDiv(
        uint256 x,
        uint256 y,
        uint256 denominator
    )
        internal
        pure
        returns (uint256 result)
    {
        require(
            denominator != 0,
            "ETS1: DIVISION_BY_ZERO"
        );

        unchecked {
            uint256 prod0;
            uint256 prod1;

            assembly {
                let mm := mulmod(x, y, not(0))

                prod0 := mul(x, y)

                prod1 := sub(
                    sub(mm, prod0),
                    lt(mm, prod0)
                )
            }

            if (prod1 == 0) {
                return prod0 / denominator;
            }

            require(
                denominator > prod1,
                "ETS1: MUL_DIV_OVERFLOW"
            );

            uint256 remainder;

            assembly {
                remainder := mulmod(
                    x,
                    y,
                    denominator
                )

                prod1 := sub(
                    prod1,
                    gt(remainder, prod0)
                )

                prod0 := sub(
                    prod0,
                    remainder
                )
            }

            uint256 twos =
                denominator & (~denominator + 1);

            assembly {
                denominator := div(
                    denominator,
                    twos
                )

                prod0 := div(
                    prod0,
                    twos
                )

                twos := add(
                    div(sub(0, twos), twos),
                    1
                )
            }

            prod0 |= prod1 * twos;

            uint256 inverse =
                (3 * denominator) ^ 2;

            inverse *= 2 - denominator * inverse;
            inverse *= 2 - denominator * inverse;
            inverse *= 2 - denominator * inverse;
            inverse *= 2 - denominator * inverse;
            inverse *= 2 - denominator * inverse;
            inverse *= 2 - denominator * inverse;

            result = prod0 * inverse;

            return result;
        }
    }

    // =================================================
    // DEX ADMINISTRATION
    // =================================================

    function configureDex(
        address router,
        address wrapped,
        address feed
    )
        external
        onlyOwner
    {
        require(
            !purchasesEnabled,
            "ETS1: DISABLE_PURCHASES_FIRST"
        );

        require(
            router != address(0) &&
            router.code.length > 0,
            "ETS1: INVALID_ROUTER"
        );

        require(
            wrapped != address(0) &&
            wrapped.code.length > 0,
            "ETS1: INVALID_WRAPPED"
        );

        require(
            feed != address(0) &&
            feed.code.length > 0,
            "ETS1: INVALID_FEED"
        );

        require(
            IETS1Router(router).WETH() == wrapped,
            "ETS1: WRAPPED_TOKEN_MISMATCH"
        );

        uint8 feedDecimals =
            IETS1PriceFeed(feed).decimals();

        require(
            feedDecimals <= 18,
            "ETS1: FEED_DECIMALS"
        );

        // Validate that the feed currently returns
        // a usable and fresh price.

        (
            uint80 roundId,
            int256 answer,
            ,
            uint256 updatedAt,
            uint80 answeredInRound
        ) = IETS1PriceFeed(feed).latestRoundData();

        require(
            roundId > 0 &&
            answer > 0 &&
            updatedAt > 0 &&
            updatedAt <= block.timestamp &&
            block.timestamp - updatedAt <= MAX_ORACLE_AGE &&
            answeredInRound >= roundId,
            "ETS1: INVALID_ORACLE_DATA"
        );

        // Remove the previous router allowance.

        if (dexRouter != address(0)) {
            _allowances[address(this)][dexRouter] = 0;

            emit Approval(
                address(this),
                dexRouter,
                0
            );
        }

        dexRouter = router;
        wrappedNative = wrapped;
        priceFeed = feed;

        dexConfigured = true;

        emit DexConfigured(
            router,
            wrapped,
            feed
        );
    }

    function setPurchasesEnabled(
        bool enabled
    )
        external
        onlyOwner
    {
        if (enabled) {
            require(
                dexConfigured,
                "ETS1: DEX_NOT_CONFIGURED"
            );

            require(
                !paused,
                "ETS1: PAUSED"
            );

            require(
                !globalCircuitBreaker,
                "ETS1: CIRCUIT_BREAKER"
            );

            _validateOracle();
        }

        purchasesEnabled = enabled;

        emit PurchasesEnabled(enabled);
    }

    function setLiquidityPercentage(
        uint256 newBps
    )
        external
        onlyOwner
    {
        require(
            newBps <= MAX_LIQUIDITY_BPS,
            "ETS1: LIQUIDITY_LIMIT"
        );

        liquidityBps = newBps;

        emit LiquidityPercentageChanged(newBps);
    }

    function setSalePrice(
        uint256 newPriceUsdE8
    )
        external
        onlyOwner
    {
        require(
            newPriceUsdE8 >= MIN_PRICE_USD_E8 &&
            newPriceUsdE8 <= MAX_PRICE_USD_E8,
            "ETS1: PRICE_OUT_OF_RANGE"
        );

        salePriceUsdE8 = newPriceUsdE8;

        emit SalePriceChanged(newPriceUsdE8);
    }

    // =================================================
    // REVENUE WITHDRAWAL
    // =================================================

    function withdrawRevenue()
        external
        onlyOwner
        nonReentrant
    {
        uint256 amount = pendingRevenue;

        require(
            amount > 0,
            "ETS1: NO_REVENUE"
        );

        pendingRevenue = 0;

        (bool success, ) =
            payable(revenueRecipient).call{
                value: amount
            }("");

        require(
            success,
            "ETS1: REVENUE_TRANSFER_FAILED"
        );

        emit RevenueWithdrawn(
            revenueRecipient,
            amount
        );
    }

    function setRevenueRecipient(
        address newRecipient
    )
        external
        onlyOwner
    {
        require(
            newRecipient != address(0),
            "ETS1: ZERO_RECIPIENT"
        );

        revenueRecipient = newRecipient;

        emit RevenueRecipientChanged(
            newRecipient
        );
    }

    // =================================================
    // TOKEN BURNING
    // =================================================

    function burn(
        uint256 amount
    )
        external
        whenNotPaused
    {
        require(
            !personalCircuitBreaker[msg.sender],
            "ETS1: PERSONAL_BREAKER"
        );

        require(
            _balances[msg.sender] >= amount,
            "ETS1: INSUFFICIENT_BALANCE"
        );

        _balances[msg.sender] -= amount;

        _totalSupply -= amount;

        burnedAmount += amount;

        emit Transfer(
            msg.sender,
            address(0),
            amount
        );

        emit TokensBurned(
            msg.sender,
            amount
        );
    }

    // =================================================
    // OWNERSHIP MANAGEMENT
    // =================================================

    function transferOwnership(
        address newOwner
    )
        external
        onlyOwner
    {
        require(
            newOwner != address(0),
            "ETS1: ZERO_OWNER"
        );

        pendingOwner = newOwner;

        emit OwnershipTransferStarted(
            owner,
            newOwner
        );
    }

    function acceptOwnership() external {
        require(
            msg.sender == pendingOwner,
            "ETS1: NOT_PENDING_OWNER"
        );

        address previousOwner = owner;

        owner = pendingOwner;

        pendingOwner = address(0);

        emit OwnershipTransferred(
            previousOwner,
            owner
        );
    }

    function cancelOwnershipTransfer()
        external
        onlyOwner
    {
        pendingOwner = address(0);
    }

    // =================================================
    // PAUSE AND CIRCUIT BREAKERS
    // =================================================

    function pause()
        external
        onlyOwner
    {
        paused = true;

        purchasesEnabled = false;

        emit ContractPaused(msg.sender);
    }

    function unpause()
        external
        onlyOwner
    {
        paused = false;

        emit ContractUnpaused(msg.sender);
    }

    function tripGlobalCircuitBreaker()
        external
        onlyOwner
    {
        globalCircuitBreaker = true;

        purchasesEnabled = false;

        emit CircuitBreakerTriggered(msg.sender);
    }

    function resetGlobalCircuitBreaker()
        external
        onlyOwner
    {
        globalCircuitBreaker = false;
    }

    function setPersonalCircuitBreaker(
        address account,
        bool enabled
    )
        external
        onlyOwner
    {
        require(
            account != address(0),
            "ETS1: ZERO_ADDRESS"
        );

        personalCircuitBreaker[account] = enabled;

        emit PersonalCircuitBreakerChanged(
            account,
            enabled
        );
    }

    // =================================================
    // ADDRESS AND BOT MANAGEMENT
    // =================================================

    function blockAddress(
        address account
    )
        external
        onlyOwner
    {
        require(
            account != address(0),
            "ETS1: ZERO_ADDRESS"
        );

        addressBlocked[account] = true;

        emit AddressBlocked(account);
    }

    function unblockAddress(
        address account
    )
        external
        onlyOwner
    {
        addressBlocked[account] = false;

        emit AddressUnblocked(account);
    }

    function blockBot(
        address account
    )
        external
        onlyOwner
    {
        require(
            account != address(0),
            "ETS1: ZERO_ADDRESS"
        );

        botBlocked[account] = true;

        emit BotBlocked(account);
    }

    function unblockBot(
        address account
    )
        external
        onlyOwner
    {
        botBlocked[account] = false;

        emit BotUnblocked(account);
    }

    function _checkBotThrottle(
        address account
    )
        internal
    {
        BotActivity storage activity =
            botActivity[account];

        if (
            block.timestamp >=
            activity.windowStart + BOT_WINDOW_SECONDS
        ) {
            activity.windowStart = block.timestamp;

            activity.calls = 1;
        } else {
            require(
                activity.calls < BOT_MAX_CALLS_PER_WINDOW,
                "ETS1: BOT_THROTTLED"
            );

            activity.calls += 1;
        }
    }

    // =================================================
    // CONTENT HASH REGISTRY
    // =================================================

    function registerContentHash(
        bytes32 contentHash
    )
        external
    {
        require(
            contentHash != bytes32(0),
            "ETS1: EMPTY_HASH"
        );

        require(
            contentHashRegistry[contentHash] == address(0),
            "ETS1: HASH_ALREADY_REGISTERED"
        );

        contentHashRegistry[contentHash] = msg.sender;

        emit ContentHashRegistered(
            contentHash,
            msg.sender
        );
    }

    // =================================================
    // ACTION REGISTRY
    // =================================================

    function registerAction(
        bytes32 action
    )
        external
        onlyOwner
    {
        require(
            action != bytes32(0),
            "ETS1: EMPTY_ACTION"
        );

        registeredActions[action] = true;

        emit ActionRegistered(
            action,
            msg.sender
        );
    }

    // =================================================
    // TOKEN MINTING
    // =================================================

    function _mint(
        address recipient,
        uint256 amount
    )
        internal
    {
        require(
            recipient != address(0),
            "ETS1: ZERO_RECIPIENT"
        );

        require(
            totalMinted + amount <= NETWORK_MAX_SUPPLY,
            "ETS1: NETWORK_CAP"
        );

        totalMinted += amount;

        _totalSupply += amount;

        _balances[recipient] += amount;

        emit Transfer(
            address(0),
            recipient,
            amount
        );
    }

    // =================================================
    // DASHBOARD VIEW FUNCTIONS
    // =================================================

    function remainingMintableSupply()
        external
        view
        returns (uint256)
    {
        return NETWORK_MAX_SUPPLY - totalMinted;
    }

    function networkChainId()
        external
        view
        returns (uint256)
    {
        return block.chainid;
    }

    function getTokenStats()
        external
        view
        returns (
            uint256 currentSupply,
            uint256 lifetimeMinted,
            uint256 lifetimeBurned,
            uint256 remainingSupply,
            uint256 maximumSupply
        )
    {
        return (
            _totalSupply,
            totalMinted,
            burnedAmount,
            NETWORK_MAX_SUPPLY - totalMinted,
            NETWORK_MAX_SUPPLY
        );
    }

    function getPurchaseStats(
        address account
    )
        external
        view
        returns (
            uint256 purchases,
            uint256 purchasedTokens,
            uint256 recordedHistory
        )
    {
        return (
            purchaseCount[account],
            totalPurchased[account],
            purchaseHistory[account]
        );
    }

    function getDashboardSettings()
        external
        view
        returns (
            bool isPaused,
            bool breakerActive,
            bool salesActive,
            bool dexReady,
            uint256 currentSalePrice,
            uint256 liquidityPercentage,
            uint256 revenueAvailable
        )
    {
        return (
            paused,
            globalCircuitBreaker,
            purchasesEnabled,
            dexConfigured,
            salePriceUsdE8,
            liquidityBps,
            pendingRevenue
        );
    }

    // =================================================
    // RECEIVE AND FALLBACK
    // =================================================

    // Accept native-coin refunds only from the configured
    // DEX router during liquidity operations.

    receive() external payable {
        require(
            msg.sender == dexRouter &&
            dexRouter != address(0),
            "ETS1: UNAUTHORIZED_NATIVE_SENDER"
        );
    }

    fallback() external payable {
        revert("ETS1: INVALID_FUNCTION");
    }
}
