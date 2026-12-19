// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {ISolution} from "./ISolution.sol";

/// @title Arena
/// @notice Competitive gas-optimization challenges scored on-chain.
/// @dev A challenge is a list of test vectors: input bytes plus the
///   expected hash of the solution's returndata for that input. A
///   submission is a deployed {ISolution} contract; the arena runs
///   every vector against it with `staticcall` under a per-vector gas
///   cap, verifies each output hash, and records the summed gas as the
///   score. Lower is better. `staticcall` is the anti-cheat foundation:
///   a solution cannot write state, so it cannot cache answers between
///   vectors or reenter the arena — what it computes, it computes from
///   the input alone, every time.
contract Arena {
    /// @notice Hard bounds that keep challenge creation and scoring
    ///   inside one transaction's gas budget.
    uint256 public constant MAX_VECTORS = 64;
    uint256 public constant MAX_INPUT_BYTES = 8192;
    uint256 public constant MAX_RETURN_BYTES = 8192;
    uint256 public constant MAX_TITLE_BYTES = 128;
    /// @notice Largest page any list view returns in one call; bigger
    ///   limits are clamped, so a view's cost stays predictable.
    uint256 public constant MAX_PAGE = 100;
    /// @notice Most paid ranks a prize split may name. Finalization
    ///   walks the paid ranks, so the bound keeps it cheap forever.
    uint256 public constant MAX_PRIZE_RANKS = 10;
    /// @notice Most distinct contributors (creator seed + sponsors)
    ///   one challenge may record. Cancellation refunds every
    ///   contributor in one call, so the bound keeps that loop's
    ///   cost predictable; existing contributors may always top up.
    uint256 public constant MAX_SPONSORS = 64;
    /// @notice Basis-point denominator for prize shares (10000 = 100%).
    uint256 public constant BPS = 10_000;
    /// @notice Most challenges one season may hold. Standings and
    ///   finalization walk season state, so the bound keeps every
    ///   season operation's cost predictable forever.
    uint256 public constant MAX_SEASON_CHALLENGES = 64;
    /// @notice Deepest finishing rank that earns season points.
    uint256 public constant MAX_POINTS_RANK = 10;
    /// @notice Largest per-vector gas cap a creator may set.
    ///   Without a ceiling a challenge could demand more gas per
    ///   vector than a block holds, making every submission
    ///   impossible while still collecting sponsor top-ups. 5M
    ///   per vector stays inside any realistic block budget for
    ///   honest challenges (the demo needs 200k).
    uint256 public constant MAX_GAS_CAP_PER_VECTOR = 5_000_000;
    /// @notice Largest solution bytecode the arena will score: the
    ///   EIP-170 contract-size limit. A bigger "solution" could only
    ///   exist via test cheatcodes or a chain without EIP-170, and
    ///   unbounded code would make the anti-cheat bytecode scan in
    ///   {submit} unbounded too — the cap keeps both honest.
    uint256 public constant MAX_SOLUTION_BYTES = 24_576;
    /// @notice Longest reveal window a hidden round may set after
    ///   the submission deadline. Bounds how long prizes and season
    ///   settlement can wait on a creator's reveal.
    uint256 public constant MAX_REVEAL_WINDOW = 30 days;
    /// @notice {HiddenDisqualified} reason: the best solution's code
    ///   changed after it scored on the public vectors.
    uint8 public constant DQ_CODE_CHANGED = 1;
    /// @notice {HiddenDisqualified} reason: the best solution failed
    ///   a hidden vector (wrong answer, revert, gas cap, oversized
    ///   return — the failing vector index is in the event).
    uint8 public constant DQ_VECTOR_FAILED = 2;
    /// @notice {practiceScore} failure codes. 0 means the solution
    ///   passed every public vector; 1-4 are bytecode-gate
    ///   rejections (the same gate {submit} applies, reported
    ///   instead of reverting); 5-7 are per-vector failures and
    ///   `failedVector` names the vector that stopped the run.
    uint8 public constant PRACTICE_OK = 0;
    uint8 public constant PRACTICE_NOT_CONTRACT = 1;
    uint8 public constant PRACTICE_TOO_LARGE = 2;
    uint8 public constant PRACTICE_PROXY = 3;
    uint8 public constant PRACTICE_FORBIDDEN_OPCODE = 4;
    uint8 public constant PRACTICE_VECTOR_FAILED = 5;
    uint8 public constant PRACTICE_WRONG_ANSWER = 6;
    uint8 public constant PRACTICE_RETURN_TOO_LARGE = 7;

    struct Challenge {
        address creator;
        string title;
        bytes[] inputs;
        bytes32[] expectedReturnHashes;
        uint256 gasCapPerVector;
        uint256 deadline;
        address leader;
        uint256 bestScore;
        uint256 submissions;
        /// @dev Every player who has scored, in first-submission
        ///   order. The leaderboard sorts a copy of this in memory;
        ///   keeping it unsorted makes `submit` O(1) no matter how
        ///   many players a challenge attracts.
        address[] players;
        /// @dev Every scored submission in order; index i is the
        ///   (i+1)-th submission. Failed submissions revert, so they
        ///   never appear here — history only holds real scores.
        Submission[] history;
        /// @notice Wei a player pays on their first scored submission
        ///   (0 = free challenge). Improvements are always free:
        ///   charging per attempt would punish the iteration the
        ///   arena exists to encourage.
        uint256 entryFee;
        /// @notice Wei held for prizes: creator seed + sponsor
        ///   top-ups + entry fees. Internal accounting only — ETH
        ///   forced in via selfdestruct is not counted and cannot be
        ///   paid out.
        uint256 prizePool;
        /// @notice Prize share per rank in basis points, rank 1
        ///   first, summing to {BPS}. Empty means winner-take-all.
        uint16[] prizeSharesBps;
        /// @notice True once the pool has been split into claimable
        ///   balances; finalization happens exactly once.
        bool finalized;
        /// @notice True once the creator cancelled the challenge
        ///   before any submission (see {cancelChallenge}). A
        ///   cancelled challenge never finalizes; its pool and
        ///   hidden bond were refunded to their contributors as
        ///   claimable balances at cancellation time.
        bool cancelled;
        /// @dev Every distinct contributor to the prize pool —
        ///   the creator's seed first when present, then sponsors
        ///   in first-top-up order. Cancellation walks this list
        ///   to refund each contributor exactly what they put in,
        ///   so a creator can never cancel to pocket sponsor money.
        address[] sponsors;
        /// @notice Season this challenge belongs to, meaningful only
        ///   when `inSeason` is true (season ids start at 0, so the
        ///   flag is what separates "season 0" from "no season").
        uint256 seasonId;
        bool inSeason;
        /// @notice Commitment to the hidden vectors, or zero when
        ///   the challenge has no hidden round. Set by
        ///   {enableHiddenRound} before any submission, so the
        ///   hidden vectors are fixed before anyone's solution is
        ///   known — the creator cannot tailor them to the field.
        bytes32 hiddenCommitment;
        /// @notice Last moment the hidden vectors may be revealed:
        ///   after `deadline` (revealing earlier would leak them
        ///   while submissions are open) and at most
        ///   {MAX_REVEAL_WINDOW} past it.
        uint256 revealDeadline;
        /// @notice Creator bond for revealing on time, held apart
        ///   from the prize pool. Returned to the creator when the
        ///   round settles; split among the players if the reveal
        ///   never comes and the challenge voids.
        uint256 hiddenBond;
        bool hiddenRevealed;
        /// @notice True when finalization voided the challenge
        ///   because the hidden vectors were never revealed.
        bool hiddenVoided;
        /// @dev Hidden vectors, stored only at reveal time so the
        ///   whole round is auditable from chain state afterwards.
        bytes[] hiddenInputs;
        bytes32[] hiddenExpectedReturnHashes;
        /// @notice Players whose best solution has been re-scored
        ///   (or disqualified) on the hidden vectors.
        uint256 hiddenScoredCount;
    }

    /// @notice A season: a creator's series of challenges whose
    ///   finishers earn championship points, so a player who is
    ///   consistently near the top outranks a one-challenge winner.
    struct Season {
        address creator;
        string title;
        /// @notice Unix time the season ends. Every attached
        ///   challenge must have its deadline at or before this, so
        ///   the whole series settles inside the season window.
        uint256 endsAt;
        /// @dev Attached challenges in attach order.
        uint256[] challengeIds;
        /// @dev Every player who has scored in a season challenge,
        ///   in first-score order. Standings sort a copy in memory;
        ///   the stored order is the final tie-break.
        address[] players;
    }

    /// @notice One scored submission, kept forever so a challenge's
    ///   whole story is readable from chain state alone (events are
    ///   cheaper, but a fresh client should not need an indexer to
    ///   show who submitted what, when, and whether it mattered).
    struct Submission {
        address player;
        address solution;
        /// @notice keccak256 of the solution's bytecode at scoring
        ///   time. Pins the score to exact code: if the address
        ///   later holds different code (upgrade, metamorphic
        ///   redeploy), {verifySubmissionCode} says so instead of
        ///   the history silently describing code that is gone.
        bytes32 codeHash;
        uint256 score;
        uint64 timestamp;
        bool personalBest;
        bool newLeader;
    }

    /// @notice What {previewSubmission} reports: the practice
    ///   result plus what {submit} would do with it right now.
    /// @notice One player's arena-wide record, aggregated by
    ///   {playerProfile} from the challenges they entered.
    struct PlayerProfile {
        uint256 entered;
        uint256 submissions;
        /// @dev Unsettled challenges where the player currently
        ///   ranks first on the board that counts (final board
        ///   once a hidden round completes).
        uint256 leading;
        /// @dev Finalized, non-voided challenges ranked first.
        uint256 wins;
        /// @dev Finalized, non-voided challenges ranked 1-3
        ///   (wins included).
        uint256 podiums;
        uint256 disqualifications;
        /// @dev Unclaimed wei across entered challenges.
        uint256 claimable;
    }

    /// @notice One creator's arena-wide record, aggregated by
    ///   {creatorProfile} from the challenges they created.
    struct CreatorProfile {
        uint256 challenges;
        uint256 seasons;
        /// @dev Accepting submissions right now.
        uint256 open;
        /// @dev Deadline passed, not yet finalized or cancelled
        ///   (hidden reveal/scoring may still be pending).
        uint256 awaitingFinalization;
        uint256 finalized;
        uint256 cancelled;
        /// @dev Seed plus any sponsor top-ups the creator made to
        ///   their own challenges (entry fees excluded).
        uint256 totalContributed;
        /// @dev Unclaimed wei on their own challenges: returned
        ///   hidden bonds, cancellation refunds, no-player pools.
        uint256 claimable;
    }

    struct SubmissionPreview {
        bool passes;
        uint256 score;
        uint8 failure;
        bool submittable;
        uint256 entryFeeDue;
        uint256 wouldRank;
        uint256 gapToLeader;
        bool wouldLead;
        bool personalBest;
    }

    Challenge[] private _challenges;
    Season[] private _seasons;

    /// @notice Best (lowest) score per challenge per player; 0 = none.
    mapping(uint256 challengeId => mapping(address player => uint256 score)) public bestOf;

    /// @notice The solution contract that set each player's best
    ///   public score. The hidden round re-scores exactly this
    ///   contract — a player cannot swap in a different solution
    ///   once the hidden vectors are known.
    mapping(uint256 challengeId => mapping(address player => address solution)) public bestSolutionOf;

    /// @notice Codehash of {bestSolutionOf} when it scored. If the
    ///   code at that address differs at hidden-scoring time, the
    ///   player is disqualified instead of re-scored.
    mapping(uint256 challengeId => mapping(address player => bytes32 codeHash)) public bestCodeHashOf;

    /// @notice Gas each player's best solution burned on the hidden
    ///   vectors; 0 until scored (and for disqualified players).
    mapping(uint256 challengeId => mapping(address player => uint256 score)) public hiddenScoreOf;

    /// @notice Public best + hidden score once hidden scoring has
    ///   run for a player; 0 until then and for disqualified
    ///   players. Final ranking, prizes and season points all read
    ///   this once a hidden round completes.
    mapping(uint256 challengeId => mapping(address player => uint256 score)) public finalScoreOf;

    /// @notice True once a player's hidden scoring has run, whether
    ///   they qualified or were disqualified.
    mapping(uint256 challengeId => mapping(address player => bool scored)) public hiddenScoredOf;

    /// @notice True when hidden scoring disqualified a player
    ///   (code changed, or a hidden vector failed). Their public
    ///   history stands; they take no final rank, prize or points.
    mapping(uint256 challengeId => mapping(address player => bool disqualified)) public disqualifiedOf;

    /// @dev Submission number (1-based) at which each player's current
    ///   best was set. Leaderboard ties break toward whoever reached
    ///   the score first, matching the leader rule in {submit}.
    mapping(uint256 challengeId => mapping(address player => uint256 seq)) private _bestSeq;

    /// @notice Wei a player may withdraw for a finalized challenge;
    ///   zeroed by {claimPrize} before any transfer.
    mapping(uint256 challengeId => mapping(address player => uint256 amount)) public claimableOf;

    /// @notice Wei each contributor put into a challenge's prize
    ///   pool: the creator's seed plus sponsor top-ups. Entry fees
    ///   are not contributions — they are the players' stake in
    ///   the split, not refundable sponsor money. Historical after
    ///   settlement: cancellation copies these amounts into
    ///   {claimableOf} and leaves the record standing.
    mapping(uint256 challengeId => mapping(address contributor => uint256 amount)) public contributionOf;

    /// @notice Championship points per season per player, awarded
    ///   when a season challenge finalizes (see {pointsForRank}).
    mapping(uint256 seasonId => mapping(address player => uint256 points)) public seasonPointsOf;

    /// @notice Challenge wins (rank 1 finishes) per season per
    ///   player; the first standings tie-break after points.
    mapping(uint256 seasonId => mapping(address player => uint256 wins)) public seasonWinsOf;

    /// @dev 1-based position in the season's player registry;
    ///   0 = never scored in this season. Doubles as the seen-check
    ///   when registering and the last standings tie-break.
    mapping(uint256 seasonId => mapping(address player => uint256 indexPlusOne)) private _seasonPlayerIndex;

    /// @dev Discovery indexes, in creation / first-entry order.
    ///   Without them a fresh client would need an event indexer
    ///   just to answer "what has this creator published?" or
    ///   "which challenges has this player entered?" — the arena's
    ///   promise is that chain state alone is enough. Appended
    ///   exactly once per challenge/season/entry, so `submit` and
    ///   creation stay O(1).
    mapping(address creator => uint256[] challengeIds) private _creatorChallenges;
    mapping(address creator => uint256[] seasonIds) private _creatorSeasons;
    mapping(address player => uint256[] challengeIds) private _playerChallenges;

    /// @notice Scored submissions per player across all challenges.
    ///   Failed submissions revert and never count, matching the
    ///   per-challenge history rule.
    mapping(address player => uint256 submissions) public submissionsOf;

    /// @dev Reentrancy mutex for {claimPrize}, the arena's only
    ///   outbound transfer. Claimable is also zeroed before paying,
    ///   so the guard is defence in depth, not the only line.
    bool private _claimLock;

    event ChallengeCreated(
        uint256 indexed challengeId, address indexed creator, string title, uint256 vectors, uint256 deadline
    );
    event PrizeAdded(uint256 indexed challengeId, address indexed sponsor, uint256 amount, uint256 prizePool);
    event ChallengeFinalized(uint256 indexed challengeId, uint256 prizePool, uint256 paidRanks);
    event ChallengeCancelled(uint256 indexed challengeId, uint256 refundedPool, uint256 refundedBond);
    event PrizeClaimed(uint256 indexed challengeId, address indexed player, uint256 amount);
    event SeasonCreated(uint256 indexed seasonId, address indexed creator, string title, uint256 endsAt);
    event ChallengeAttachedToSeason(uint256 indexed seasonId, uint256 indexed challengeId);
    event SeasonPointsAwarded(
        uint256 indexed seasonId, uint256 indexed challengeId, address indexed player, uint256 rank, uint256 points
    );
    event HiddenRoundEnabled(uint256 indexed challengeId, bytes32 commitment, uint256 revealDeadline, uint256 bond);
    event HiddenVectorsRevealed(uint256 indexed challengeId, uint256 vectors);
    event HiddenScored(uint256 indexed challengeId, address indexed player, uint256 hiddenScore, uint256 finalScore);
    event HiddenDisqualified(uint256 indexed challengeId, address indexed player, uint8 reason, uint256 vector);
    event HiddenRoundVoided(uint256 indexed challengeId, uint256 bond, uint256 players);
    event SubmissionScored(
        uint256 indexed challengeId,
        address indexed player,
        address solution,
        bytes32 codeHash,
        uint256 score,
        bool personalBest,
        bool newLeader
    );

    error EmptyTitle();
    error TitleTooLong();
    error NoVectors();
    error TooManyVectors();
    error VectorLengthMismatch();
    error InputTooLarge(uint256 vector);
    error ZeroGasCap();
    error GasCapTooLarge(uint256 gasCapPerVector);
    error DeadlineInPast();
    error UnknownChallenge(uint256 challengeId);
    error ChallengeClosed(uint256 challengeId);
    error SolutionNotContract();
    error SolutionTooLarge(uint256 size);
    error ProxySolution();
    error ForbiddenOpcode(uint8 opcode);
    error VectorFailed(uint256 vector);
    error WrongAnswer(uint256 vector);
    error ReturnTooLarge(uint256 vector);
    error InvalidPrizeShares();
    error WrongEntryFee(uint256 expected, uint256 sent);
    error ZeroPrize();
    error PrizeClosed(uint256 challengeId);
    error ChallengeNotEnded(uint256 challengeId);
    error AlreadyFinalized(uint256 challengeId);
    error ChallengeIsCancelled(uint256 challengeId);
    error TooManySponsors(uint256 challengeId);
    error NothingToClaim(uint256 challengeId);
    error TransferFailed();
    error ReentrantClaim();
    error UnknownSeason(uint256 seasonId);
    error SeasonEndInPast();
    error SeasonEnded(uint256 seasonId);
    error SeasonFull(uint256 seasonId);
    error NotSeasonCreator(uint256 seasonId);
    error NotChallengeCreator(uint256 challengeId);
    error ChallengeAlreadyInSeason(uint256 challengeId);
    error ChallengeHasSubmissions(uint256 challengeId);
    error DeadlineAfterSeasonEnd(uint256 challengeId);
    error HiddenAlreadyEnabled(uint256 challengeId);
    error HiddenCommitmentEmpty();
    error HiddenBondRequired();
    error RevealDeadlineInvalid(uint256 challengeId);
    error HiddenNotEnabled(uint256 challengeId);
    error HiddenAlreadyRevealed(uint256 challengeId);
    error RevealTooEarly(uint256 challengeId);
    error RevealWindowClosed(uint256 challengeId);
    error CommitmentMismatch(uint256 challengeId);
    error HiddenNotRevealed(uint256 challengeId);
    error HiddenScoringIncomplete(uint256 challengeId, uint256 scored, uint256 players);
    error PlayerNotScored(uint256 challengeId, address player);
    error AlreadyHiddenScored(uint256 challengeId, address player);

    /// @notice True when `solution` is an EIP-1167 minimal proxy:
    ///   45 bytes of forwarding code around a 20-byte implementation
    ///   address. Proxies are rejected as solutions because the code
    ///   that scored must be the code at the submitted address —
    ///   a proxy's behaviour lives in another contract that its
    ///   owner can point elsewhere (or whose own logic can change),
    ///   so a score pinned to the proxy address would prove
    ///   nothing about what runs there tomorrow. Clients can call
    ///   this before submitting to fail fast with a clear reason.
    function isMinimalProxy(address solution) public view returns (bool) {
        bytes memory code = solution.code;
        if (code.length != 45) return false;
        // EIP-1167 runtime: prefix, implementation, suffix.
        bytes memory prefix = hex"363d3d373d3d3d363d73";
        bytes memory suffix = hex"5af43d82803e903d91602b57fd5bf3";
        for (uint256 i = 0; i < prefix.length; ++i) {
            if (code[i] != prefix[i]) return false;
        }
        for (uint256 i = 0; i < suffix.length; ++i) {
            if (code[30 + i] != suffix[i]) return false;
        }
        return true;
    }

    /// @notice The first code-forwarding opcode in a solution's
    ///   bytecode — DELEGATECALL (0xf4) or CALLCODE (0xf2) — or 0
    ///   when there is none. Either opcode lets a solution execute
    ///   another contract's code as its own, which is a proxy by
    ///   another name: the scored behaviour could change after
    ///   scoring by changing the target. Plain CALL/STATICCALL
    ///   stay legal (precompiles are legitimate golf tools); the
    ///   residual oracle risk is documented in docs/anti-cheat.md.
    /// @dev Walks real instruction boundaries, skipping PUSH
    ///   immediates, so 0xf4 inside pushed data is not a false
    ///   positive. The Solidity metadata trailer (CBOR + 2-byte
    ///   length) is excluded for the same reason: its hash bytes
    ///   are data, not code, and scanning them would randomly
    ///   reject honest compiled solutions. Dead code after a
    ///   RETURN still counts — golfed solutions should not carry
    ///   forwarding opcodes anywhere.
    function forbiddenOpcode(address solution) public view returns (uint8) {
        bytes memory code = solution.code;
        uint256 end = code.length;
        if (end > 2) {
            uint256 metaLength = (uint256(uint8(code[end - 2])) << 8) | uint256(uint8(code[end - 1]));
            if (metaLength > 0 && metaLength + 2 < end) {
                bytes1 first = code[end - metaLength - 2];
                if (first == 0xa1 || first == 0xa2 || first == 0xa3) {
                    end = end - metaLength - 2;
                }
            }
        }
        // Assembly walk: this runs on every submission over up to
        // MAX_SOLUTION_BYTES of code, and the submitter pays for
        // it — a Solidity byte loop costs several times more.
        uint8 found = 0;
        assembly {
            let data := add(code, 0x20)
            let i := 0
            for {} lt(i, end) {} {
                let opcode := byte(0, mload(add(data, i)))
                if or(eq(opcode, 0xf4), eq(opcode, 0xf2)) {
                    found := opcode
                    break
                }
                switch and(gt(opcode, 0x5f), lt(opcode, 0x80))
                case 1 {
                    // PUSH1..PUSH32: skip opcode + immediate bytes.
                    i := add(i, sub(opcode, 0x5e))
                }
                default { i := add(i, 1) }
            }
        }
        return found;
    }

    /// @notice One-call anti-cheat report for a candidate solution,
    ///   so a client can explain a rejection before the player
    ///   pays for a reverting submission. `eligible` is exactly
    ///   the bytecode gate {submit} applies (the vectors still
    ///   have to pass, of course).
    function inspectSolution(address solution)
        external
        view
        returns (uint256 size, bytes32 codeHash, bool minimalProxy, uint8 forbidden, bool eligible)
    {
        size = solution.code.length;
        codeHash = solution.codehash;
        minimalProxy = isMinimalProxy(solution);
        forbidden = forbiddenOpcode(solution);
        eligible = size > 0 && size <= MAX_SOLUTION_BYTES && !minimalProxy && forbidden == 0;
    }

    /// @notice True when the code at a past submission's solution
    ///   address is still byte-for-byte the code that scored.
    ///   False means the address was upgraded or metamorphically
    ///   redeployed after scoring — the recorded score stands as
    ///   history, but nobody should trust that address to still
    ///   be the solution that earned it.
    function verifySubmissionCode(uint256 challengeId, uint256 index) external view returns (bool) {
        Submission storage s = _challenge(challengeId).history[index];
        return s.solution.codehash == s.codeHash;
    }

    /// @notice The hash a creator registers for a vector whose correct
    ///   output is `output`: the arena hashes the raw returndata of
    ///   `solve`, which for a `bytes` return is `abi.encode(output)`.
    function expectedHash(bytes memory output) public pure returns (bytes32) {
        return keccak256(abi.encode(output));
    }

    /// @notice Register a new challenge.
    /// @param title Human-readable challenge name.
    /// @param inputs One input byte string per test vector.
    /// @param expectedReturnHashes `expectedHash(correctOutput)` per
    ///   vector, same order and length as `inputs`.
    /// @param gasCapPerVector Gas forwarded to each `solve` call; a
    ///   solution needing more fails that vector and the submission.
    /// @param deadline Unix time after which submissions close.
    /// @return challengeId The new challenge's id (sequential from 0).
    function createChallenge(
        string calldata title,
        bytes[] calldata inputs,
        bytes32[] calldata expectedReturnHashes,
        uint256 gasCapPerVector,
        uint256 deadline
    ) external returns (uint256 challengeId) {
        uint16[] memory noShares = new uint16[](0);
        return _createChallenge(title, inputs, expectedReturnHashes, gasCapPerVector, deadline, 0, noShares, 0);
    }

    /// @notice Register a challenge with prizes. `msg.value` seeds
    ///   the prize pool; sponsors may top it up with {addPrize} and
    ///   entry fees join it as players enter.
    /// @param entryFee Wei charged on a player's first scored
    ///   submission (0 = free). Later improvements cost nothing.
    /// @param prizeSharesBps Share of the pool per rank in basis
    ///   points, rank 1 first, at most {MAX_PRIZE_RANKS} ranks,
    ///   each positive, summing to exactly {BPS}. An empty array
    ///   means winner-take-all.
    function createChallenge(
        string calldata title,
        bytes[] calldata inputs,
        bytes32[] calldata expectedReturnHashes,
        uint256 gasCapPerVector,
        uint256 deadline,
        uint256 entryFee,
        uint16[] calldata prizeSharesBps
    ) external payable returns (uint256 challengeId) {
        _validateShares(prizeSharesBps);
        return _createChallenge(
            title, inputs, expectedReturnHashes, gasCapPerVector, deadline, entryFee, prizeSharesBps, msg.value
        );
    }

    /// @dev Shares are either empty (winner-take-all) or a complete
    ///   split: bounded ranks, no zero share (a paid rank that pays
    ///   nothing is a configuration mistake, not a prize), and a
    ///   sum of exactly 100% so no part of the pool is unassigned.
    function _validateShares(uint16[] calldata shares) internal pure {
        if (shares.length == 0) return;
        if (shares.length > MAX_PRIZE_RANKS) revert InvalidPrizeShares();
        uint256 sum = 0;
        for (uint256 i = 0; i < shares.length; ++i) {
            if (shares[i] == 0) revert InvalidPrizeShares();
            sum += shares[i];
        }
        if (sum != BPS) revert InvalidPrizeShares();
    }

    function _createChallenge(
        string calldata title,
        bytes[] calldata inputs,
        bytes32[] calldata expectedReturnHashes,
        uint256 gasCapPerVector,
        uint256 deadline,
        uint256 entryFee,
        uint16[] memory prizeSharesBps,
        uint256 seedPool
    ) internal returns (uint256 challengeId) {
        uint256 titleBytes = bytes(title).length;
        if (titleBytes == 0) revert EmptyTitle();
        if (titleBytes > MAX_TITLE_BYTES) revert TitleTooLong();
        if (inputs.length == 0) revert NoVectors();
        if (inputs.length > MAX_VECTORS) revert TooManyVectors();
        if (inputs.length != expectedReturnHashes.length) revert VectorLengthMismatch();
        if (gasCapPerVector == 0) revert ZeroGasCap();
        if (gasCapPerVector > MAX_GAS_CAP_PER_VECTOR) revert GasCapTooLarge(gasCapPerVector);
        if (deadline <= block.timestamp) revert DeadlineInPast();
        for (uint256 i = 0; i < inputs.length; ++i) {
            if (inputs[i].length > MAX_INPUT_BYTES) revert InputTooLarge(i);
        }

        challengeId = _challenges.length;
        Challenge storage c = _challenges.push();
        c.creator = msg.sender;
        c.title = title;
        for (uint256 i = 0; i < inputs.length; ++i) {
            c.inputs.push(inputs[i]);
            c.expectedReturnHashes.push(expectedReturnHashes[i]);
        }
        c.gasCapPerVector = gasCapPerVector;
        c.deadline = deadline;
        c.entryFee = entryFee;
        c.prizePool = seedPool;
        if (seedPool > 0) _recordContribution(challengeId, c, msg.sender, seedPool);
        for (uint256 i = 0; i < prizeSharesBps.length; ++i) {
            c.prizeSharesBps.push(prizeSharesBps[i]);
        }

        _creatorChallenges[msg.sender].push(challengeId);

        // Emit from storage: with eight parameters in scope, naming
        // the calldata locals again here overflows the stack.
        emit ChallengeCreated(challengeId, c.creator, c.title, c.inputs.length, c.deadline);
        if (c.prizePool > 0) emit PrizeAdded(challengeId, c.creator, c.prizePool, c.prizePool);
    }

    /// @notice Score a deployed solution contract against a challenge.
    /// @dev Runs every vector; any failure (revert, out of gas under
    ///   the cap, oversized or wrong output) reverts the whole
    ///   submission, so a score always means "correct on all vectors".
    ///   Only improvements replace a player's stored best, and ties
    ///   keep the earlier leader.
    /// @notice On a prize challenge the first scored submission must
    ///   carry exactly the entry fee as `msg.value`; it joins the
    ///   prize pool. Every later submission from that player must
    ///   carry nothing — improvements are free, and exactness means
    ///   no wei is ever stranded by an overpayment. A failed first
    ///   attempt reverts whole, fee included, so nobody pays for a
    ///   solution that never scored.
    /// @return score Total measured gas across all vectors.
    function submit(uint256 challengeId, address solution) external payable returns (uint256 score) {
        Challenge storage c = _challenge(challengeId);
        if (c.cancelled) revert ChallengeIsCancelled(challengeId);
        if (block.timestamp > c.deadline) revert ChallengeClosed(challengeId);
        if (solution.code.length == 0) revert SolutionNotContract();
        if (solution.code.length > MAX_SOLUTION_BYTES) revert SolutionTooLarge(solution.code.length);
        if (isMinimalProxy(solution)) revert ProxySolution();
        uint8 forbidden = forbiddenOpcode(solution);
        if (forbidden != 0) revert ForbiddenOpcode(forbidden);
        uint256 expectedFee = bestOf[challengeId][msg.sender] == 0 ? c.entryFee : 0;
        if (msg.value != expectedFee) revert WrongEntryFee(expectedFee, msg.value);

        uint256 vectors = c.inputs.length;
        for (uint256 i = 0; i < vectors; ++i) {
            score += _runVector(c, solution, i);
        }

        if (msg.value > 0) c.prizePool += msg.value;
        c.submissions += 1;
        uint256 previousBest = bestOf[challengeId][msg.sender];
        if (previousBest == 0) {
            // First scored submission: join the player registry.
            // bestOf is only ever written with a positive score, so
            // zero reliably means "not registered yet".
            c.players.push(msg.sender);
            _playerChallenges[msg.sender].push(challengeId);
        }
        submissionsOf[msg.sender] += 1;
        if (previousBest == 0 && c.inSeason) {
            // First score in this season: join its player registry,
            // so standings include everyone who showed up — even a
            // player who never reaches the points ranks.
            _registerSeasonPlayer(c.seasonId, msg.sender);
        }
        bool personalBest = previousBest == 0 || score < previousBest;
        if (personalBest) {
            bestOf[challengeId][msg.sender] = score;
            _bestSeq[challengeId][msg.sender] = c.submissions;
            bestSolutionOf[challengeId][msg.sender] = solution;
            bestCodeHashOf[challengeId][msg.sender] = solution.codehash;
        }
        bool newLeader = c.leader == address(0) || score < c.bestScore;
        if (newLeader) {
            c.leader = msg.sender;
            c.bestScore = score;
        }

        c.history
            .push(
                Submission({
                    player: msg.sender,
                    solution: solution,
                    codeHash: solution.codehash,
                    score: score,
                    timestamp: uint64(block.timestamp),
                    personalBest: personalBest,
                    newLeader: newLeader
                })
            );

        emit SubmissionScored(challengeId, msg.sender, solution, solution.codehash, score, personalBest, newLeader);
    }

    /// @notice Dry-run a solution against a challenge's public
    ///   vectors without submitting: no entry fee, no history, no
    ///   leaderboard change. This is the loop a player actually
    ///   lives in — deploy a candidate, measure it, golf it again —
    ///   and it should not cost a reverting transaction (or an
    ///   entry fee) to learn that vector 3 returns the wrong
    ///   answer. Failures are reported, never reverted, so one
    ///   `eth_call` explains itself.
    /// @dev Measurement is identical to {submit}: same bytecode
    ///   gate, same `staticcall` per vector under the same gas
    ///   cap, same summed `gasleft()` deltas — a passing practice
    ///   score is the score {submit} would record for the same
    ///   code. Deliberately ignored: the deadline, cancellation
    ///   and the entry fee (practising on a closed challenge is
    ///   how players learn), and hidden vectors, which stay
    ///   secret until reveal by construction. On a vector failure
    ///   `score` is the partial sum through the failing vector —
    ///   diagnostic only, never comparable to a full score. On a
    ///   gate failure `score` is 0 and `failedVector` is
    ///   `type(uint256).max`, since no vector ran.
    /// @return passes True when the gate and every vector pass.
    /// @return score Full score when `passes`, partial sum on a
    ///   vector failure, 0 on a gate failure.
    /// @return failedVector Index of the failing vector, or
    ///   `type(uint256).max` when no vector failed.
    /// @return failure One of the `PRACTICE_*` codes.
    function practiceScore(uint256 challengeId, address solution)
        external
        view
        returns (bool passes, uint256 score, uint256 failedVector, uint8 failure)
    {
        return _practiceScore(challengeId, solution);
    }

    function _practiceScore(uint256 challengeId, address solution)
        internal
        view
        returns (bool passes, uint256 score, uint256 failedVector, uint8 failure)
    {
        Challenge storage c = _challenge(challengeId);
        failure = _practiceGate(solution);
        if (failure != PRACTICE_OK) return (false, 0, type(uint256).max, failure);
        uint256 vectors = c.inputs.length;
        for (uint256 i = 0; i < vectors; ++i) {
            (uint8 status, uint256 used) =
                _measureVector(solution, c.inputs[i], c.expectedReturnHashes[i], c.gasCapPerVector);
            score += used;
            if (status != 0) {
                // _measureVector: 1 failed, 2 wrong, 3 too large.
                return (false, score, i, PRACTICE_VECTOR_FAILED + status - 1);
            }
        }
        return (true, score, type(uint256).max, PRACTICE_OK);
    }

    /// @notice Per-vector practice breakdown: where the gas goes,
    ///   vector by vector. Unlike {practiceScore}, which stops at
    ///   the first failure exactly as {submit} does, the breakdown
    ///   runs every vector — a player fixing vector 1 wants to
    ///   know vector 4 is also wrong in the same call, and a
    ///   player golfing wants the expensive vector named, not
    ///   just the total.
    /// @dev `vectorFailures[i]` is PRACTICE_OK or the PRACTICE_*
    ///   code for that vector; `gasUsed[i]` is its measured gas
    ///   (for a failing vector, the gas burned before it failed).
    ///   When every vector passes, the `gasUsed` entries sum to
    ///   the {practiceScore} score. A gate failure runs no
    ///   vectors: both arrays are empty and `failure` is the gate
    ///   code. Otherwise `failure` is the first vector failure,
    ///   or PRACTICE_OK.
    function practiceBreakdown(uint256 challengeId, address solution)
        external
        view
        returns (uint8 failure, uint8[] memory vectorFailures, uint256[] memory gasUsed)
    {
        Challenge storage c = _challenge(challengeId);
        failure = _practiceGate(solution);
        if (failure != PRACTICE_OK) {
            return (failure, new uint8[](0), new uint256[](0));
        }
        uint256 vectors = c.inputs.length;
        vectorFailures = new uint8[](vectors);
        gasUsed = new uint256[](vectors);
        failure = PRACTICE_OK;
        for (uint256 i = 0; i < vectors; ++i) {
            (uint8 status, uint256 used) =
                _measureVector(solution, c.inputs[i], c.expectedReturnHashes[i], c.gasCapPerVector);
            gasUsed[i] = used;
            if (status != 0) {
                vectorFailures[i] = PRACTICE_VECTOR_FAILED + status - 1;
                if (failure == PRACTICE_OK) failure = vectorFailures[i];
            }
        }
    }

    /// @notice Full submission preview for one player: the
    ///   practice result plus exactly what {submit} would do
    ///   with it right now — whether the challenge is still
    ///   open, the entry fee that would be due, the rank the
    ///   score would hold, the gap to the leader, and whether
    ///   it improves the player's best. A client renders one
    ///   honest "submit?" screen from this single call instead
    ///   of stitching five views together and guessing.
    /// @dev Rank uses the board's own order: lower score first,
    ///   and an existing player on the same score ranks ahead,
    ///   because they reached it earlier — a tying preview
    ///   never promises the lead. A score that does not beat
    ///   the player's existing best changes nothing, so the
    ///   preview reports their current rank and gap. Closed or
    ///   cancelled challenges preview the practice result with
    ///   `submittable` false and rank 0: the vectors still
    ///   measure, but no rank is on offer.
    function previewSubmission(uint256 challengeId, address player, address solution)
        external
        view
        returns (SubmissionPreview memory preview)
    {
        Challenge storage c = _challenge(challengeId);
        uint256 failedVector;
        (preview.passes, preview.score, failedVector, preview.failure) = _practiceScore(challengeId, solution);
        preview.submittable = !c.cancelled && block.timestamp <= c.deadline;
        if (!preview.submittable) return preview;
        uint256 existingBest = bestOf[challengeId][player];
        preview.entryFeeDue = existingBest == 0 ? c.entryFee : 0;
        if (!preview.passes) return preview;
        preview.personalBest = existingBest == 0 || preview.score < existingBest;
        uint256 effective = preview.personalBest ? preview.score : existingBest;
        preview.wouldRank = _previewRank(challengeId, c, player, effective, preview.personalBest);
        preview.gapToLeader = c.leader != address(0) && effective > c.bestScore ? effective - c.bestScore : 0;
        preview.wouldLead = preview.wouldRank == 1;
    }

    /// @dev Rank `effective` would hold for `player`. A new
    ///   personal best is reached now, so every existing score
    ///   at or below it ranks ahead (ties keep the earlier
    ///   player). An unchanged best keeps its original
    ///   sequence, so only players ranking strictly before it
    ///   in board order count.
    function _previewRank(uint256 challengeId, Challenge storage c, address player, uint256 effective, bool isNewBest)
        internal
        view
        returns (uint256 rank)
    {
        rank = 1;
        for (uint256 i = 0; i < c.players.length; ++i) {
            address other = c.players[i];
            if (other == player) continue;
            uint256 otherBest = bestOf[challengeId][other];
            bool ahead = isNewBest
                ? otherBest <= effective
                : _ranksBefore(otherBest, _bestSeq[challengeId][other], effective, _bestSeq[challengeId][player]);
            if (ahead) ++rank;
        }
    }

    /// @dev The {submit} bytecode gate as a report: the first
    ///   `PRACTICE_*` gate code that applies, or PRACTICE_OK.
    ///   Order matches {submit}'s revert order exactly, so the
    ///   practice explanation is the revert the player avoided.
    function _practiceGate(address solution) internal view returns (uint8) {
        if (solution.code.length == 0) return PRACTICE_NOT_CONTRACT;
        if (solution.code.length > MAX_SOLUTION_BYTES) return PRACTICE_TOO_LARGE;
        if (isMinimalProxy(solution)) return PRACTICE_PROXY;
        if (forbiddenOpcode(solution) != 0) return PRACTICE_FORBIDDEN_OPCODE;
        return PRACTICE_OK;
    }

    /// @notice The commitment a creator registers for hidden
    ///   vectors: a hash of the inputs, expected return hashes and
    ///   a secret salt. The salt must be a full-entropy random
    ///   bytes32 kept secret until reveal — with a guessable salt
    ///   (or none) anyone could brute-force likely hidden inputs
    ///   against the commitment and overfit to them anyway.
    function hiddenCommitmentFor(bytes[] memory inputs, bytes32[] memory expectedReturnHashes, bytes32 salt)
        public
        pure
        returns (bytes32)
    {
        return keccak256(abi.encode(inputs, expectedReturnHashes, salt));
    }

    /// @notice Add a hidden-vector round to your challenge: commit
    ///   to extra test vectors now, reveal them after the
    ///   submission deadline, and every player's best solution is
    ///   re-scored on them before prizes settle. A solution that
    ///   hardcoded the public vectors fails here, however cheap it
    ///   looked. `msg.value` is a reveal bond: returned to you when
    ///   the round settles, split among the players if you never
    ///   reveal and the challenge voids.
    /// @dev Creator only, once, and only before anyone has scored —
    ///   players must know the full rules before they enter, and
    ///   the commitment must predate every solution it will judge.
    ///   The reveal deadline sits after the submission deadline
    ///   (revealing earlier would leak the vectors while entries
    ///   are open), at most {MAX_REVEAL_WINDOW} past it, and inside
    ///   the season window when the challenge belongs to a season.
    /// @param commitment `hiddenCommitmentFor(hiddenInputs,
    ///   hiddenExpectedHashes, salt)` with a secret random salt.
    /// @param revealDeadline Last moment {revealHiddenVectors} may
    ///   be called.
    function enableHiddenRound(uint256 challengeId, bytes32 commitment, uint256 revealDeadline) external payable {
        Challenge storage c = _challenge(challengeId);
        if (msg.sender != c.creator) revert NotChallengeCreator(challengeId);
        if (c.cancelled) revert ChallengeIsCancelled(challengeId);
        if (c.hiddenCommitment != bytes32(0)) revert HiddenAlreadyEnabled(challengeId);
        if (commitment == bytes32(0)) revert HiddenCommitmentEmpty();
        if (msg.value == 0) revert HiddenBondRequired();
        if (c.submissions > 0) revert ChallengeHasSubmissions(challengeId);
        if (block.timestamp > c.deadline) revert ChallengeClosed(challengeId);
        if (revealDeadline <= c.deadline || revealDeadline > c.deadline + MAX_REVEAL_WINDOW) {
            revert RevealDeadlineInvalid(challengeId);
        }
        if (c.inSeason && revealDeadline > _seasons[c.seasonId].endsAt) {
            revert RevealDeadlineInvalid(challengeId);
        }
        c.hiddenCommitment = commitment;
        c.revealDeadline = revealDeadline;
        c.hiddenBond = msg.value;
        emit HiddenRoundEnabled(challengeId, commitment, revealDeadline, msg.value);
    }

    /// @notice Hidden-round state in one call: whether a round is
    ///   enabled, its commitment, reveal deadline and bond, whether
    ///   it has been revealed or voided, how many hidden vectors
    ///   were revealed, and how many of the challenge's players
    ///   have been hidden-scored so far.
    function hiddenStatus(uint256 challengeId)
        external
        view
        returns (
            bool enabled,
            bytes32 commitment,
            uint256 revealDeadline,
            uint256 bond,
            bool revealed,
            bool voided,
            uint256 hiddenVectors,
            uint256 scoredPlayers,
            uint256 totalPlayers
        )
    {
        Challenge storage c = _challenge(challengeId);
        return (
            c.hiddenCommitment != bytes32(0),
            c.hiddenCommitment,
            c.revealDeadline,
            c.hiddenBond,
            c.hiddenRevealed,
            c.hiddenVoided,
            c.hiddenInputs.length,
            c.hiddenScoredCount,
            c.players.length
        );
    }

    /// @notice Reveal the hidden vectors after the submission
    ///   deadline. Anyone who knows the vectors and salt may call
    ///   this — the commitment is what binds them, not the caller —
    ///   so a creator can hand the reveal to a backup instead of
    ///   being a single point of failure. Revealed vectors are
    ///   stored on-chain, making the round auditable afterwards.
    /// @dev Only inside the reveal window: after `deadline`
    ///   (earlier would leak the vectors while submissions are
    ///   open and let late entrants overfit) and no later than
    ///   `revealDeadline` (later, the challenge voids instead —
    ///   see {finalize}). Vector count and input sizes obey the
    ///   same bounds as public vectors, so hidden scoring costs
    ///   what public scoring cost.
    function revealHiddenVectors(
        uint256 challengeId,
        bytes[] calldata inputs,
        bytes32[] calldata expectedReturnHashes,
        bytes32 salt
    ) external {
        Challenge storage c = _challenge(challengeId);
        if (c.cancelled) revert ChallengeIsCancelled(challengeId);
        if (c.hiddenCommitment == bytes32(0)) revert HiddenNotEnabled(challengeId);
        if (c.hiddenRevealed) revert HiddenAlreadyRevealed(challengeId);
        if (block.timestamp <= c.deadline) revert RevealTooEarly(challengeId);
        if (block.timestamp > c.revealDeadline) revert RevealWindowClosed(challengeId);
        if (inputs.length == 0) revert NoVectors();
        if (inputs.length > MAX_VECTORS) revert TooManyVectors();
        if (inputs.length != expectedReturnHashes.length) revert VectorLengthMismatch();
        for (uint256 i = 0; i < inputs.length; ++i) {
            if (inputs[i].length > MAX_INPUT_BYTES) revert InputTooLarge(i);
        }
        if (hiddenCommitmentFor(inputs, expectedReturnHashes, salt) != c.hiddenCommitment) {
            revert CommitmentMismatch(challengeId);
        }
        for (uint256 i = 0; i < inputs.length; ++i) {
            c.hiddenInputs.push(inputs[i]);
            c.hiddenExpectedReturnHashes.push(expectedReturnHashes[i]);
        }
        c.hiddenRevealed = true;
        emit HiddenVectorsRevealed(challengeId, inputs.length);
    }

    /// @notice One revealed hidden vector, for auditing the round
    ///   after reveal. Reverts before reveal — there is nothing
    ///   stored to read, by design.
    function getHiddenVector(uint256 challengeId, uint256 vector)
        external
        view
        returns (bytes memory input, bytes32 expectedReturnHash)
    {
        Challenge storage c = _challenge(challengeId);
        if (!c.hiddenRevealed) revert HiddenNotRevealed(challengeId);
        return (c.hiddenInputs[vector], c.hiddenExpectedReturnHashes[vector]);
    }

    /// @notice Re-score one player's best solution on the revealed
    ///   hidden vectors. Anyone may call this — scoring is
    ///   permissionless so settlement can never be held hostage by
    ///   an absent creator or player. The exact contract that set
    ///   the player's public best is re-run under the same
    ///   per-vector gas cap; passing every hidden vector sets
    ///   `finalScore = public best + hidden gas`, failing any one
    ///   (or having changed code since scoring) disqualifies the
    ///   player from the final ranking, prizes and season points.
    /// @return qualified True when the player passed and now holds
    ///   a final score; false when disqualified.
    function scoreHidden(uint256 challengeId, address player) external returns (bool qualified) {
        Challenge storage c = _challenge(challengeId);
        if (!c.hiddenRevealed) revert HiddenNotRevealed(challengeId);
        if (bestOf[challengeId][player] == 0) revert PlayerNotScored(challengeId, player);
        if (hiddenScoredOf[challengeId][player]) revert AlreadyHiddenScored(challengeId, player);
        return _scoreHidden(challengeId, c, player);
    }

    /// @notice Hidden-score a page of the player registry in one
    ///   call, skipping players already scored. Returns how many
    ///   players this call scored, so a keeper can page with
    ///   `offset`/`limit` (clamped like every list view) until it
    ///   returns 0 — each player's scoring is bounded by the
    ///   hidden vector count and gas cap, never by the field size.
    function scoreHiddenBatch(uint256 challengeId, uint256 offset, uint256 limit) external returns (uint256 scored) {
        Challenge storage c = _challenge(challengeId);
        if (!c.hiddenRevealed) revert HiddenNotRevealed(challengeId);
        uint256 count = _pageSize(c.players.length, offset, limit);
        for (uint256 i = 0; i < count; ++i) {
            address player = c.players[offset + i];
            if (hiddenScoredOf[challengeId][player]) continue;
            _scoreHidden(challengeId, c, player);
            ++scored;
        }
    }

    /// @dev The hidden re-score itself. Code identity is checked
    ///   first: the pinned codehash must still be the code at the
    ///   best solution's address, or the player is disqualified
    ///   without running a vector — re-scoring different code than
    ///   the code that earned the public score would prove
    ///   nothing. Exactly-once is enforced by the callers'
    ///   `hiddenScoredOf` check / skip, and the flag is set before
    ///   any external call here as well.
    function _scoreHidden(uint256 challengeId, Challenge storage c, address player) internal returns (bool) {
        hiddenScoredOf[challengeId][player] = true;
        c.hiddenScoredCount += 1;
        address solution = bestSolutionOf[challengeId][player];
        if (solution.codehash != bestCodeHashOf[challengeId][player]) {
            disqualifiedOf[challengeId][player] = true;
            emit HiddenDisqualified(challengeId, player, DQ_CODE_CHANGED, 0);
            return false;
        }
        uint256 hiddenScore = 0;
        for (uint256 i = 0; i < c.hiddenInputs.length; ++i) {
            (uint8 status, uint256 used) =
                _measureVector(solution, c.hiddenInputs[i], c.hiddenExpectedReturnHashes[i], c.gasCapPerVector);
            if (status != 0) {
                disqualifiedOf[challengeId][player] = true;
                emit HiddenDisqualified(challengeId, player, DQ_VECTOR_FAILED, i);
                return false;
            }
            hiddenScore += used;
        }
        hiddenScoreOf[challengeId][player] = hiddenScore;
        uint256 finalScore = bestOf[challengeId][player] + hiddenScore;
        finalScoreOf[challengeId][player] = finalScore;
        emit HiddenScored(challengeId, player, hiddenScore, finalScore);
        return true;
    }

    /// @dev True when a hidden round has fully settled the field:
    ///   revealed, and every player hidden-scored. Only then do
    ///   the leaderboard, {rankOf} and {finalize} switch from
    ///   public scores to final scores — the board flips once,
    ///   atomically, instead of mixing public and final scores
    ///   while scoring is still in progress.
    function _hiddenComplete(Challenge storage c) internal view returns (bool) {
        return c.hiddenRevealed && c.hiddenScoredCount == c.players.length;
    }

    /// @dev Record a pool contribution, registering first-time
    ///   contributors so cancellation can refund them. The cap is
    ///   on distinct contributors, not top-ups: a known sponsor
    ///   may always add more, a new one past {MAX_SPONSORS} may
    ///   not join (their money would make the cancellation refund
    ///   loop unbounded).
    function _recordContribution(uint256 challengeId, Challenge storage c, address contributor, uint256 amount)
        internal
    {
        if (contributionOf[challengeId][contributor] == 0) {
            if (c.sponsors.length >= MAX_SPONSORS) revert TooManySponsors(challengeId);
            c.sponsors.push(contributor);
        }
        contributionOf[challengeId][contributor] += amount;
    }

    /// @notice Sponsor top-up: anyone may add to a challenge's prize
    ///   pool while it is still open. The pool freezes at the
    ///   deadline so the split finalization computes is the split
    ///   players competed for.
    function addPrize(uint256 challengeId) external payable {
        Challenge storage c = _challenge(challengeId);
        if (msg.value == 0) revert ZeroPrize();
        if (c.cancelled) revert ChallengeIsCancelled(challengeId);
        if (block.timestamp > c.deadline || c.finalized) revert PrizeClosed(challengeId);
        _recordContribution(challengeId, c, msg.sender, msg.value);
        c.prizePool += msg.value;
        emit PrizeAdded(challengeId, msg.sender, msg.value, c.prizePool);
    }

    /// @notice Prize state of a challenge. `sharesBps` is the
    ///   effective split: a challenge created with no shares reads
    ///   back as a single 10000 (winner-take-all), so clients never
    ///   special-case the empty array.
    function getPrizeInfo(uint256 challengeId)
        external
        view
        returns (uint256 entryFee, uint256 prizePool, bool finalized, uint16[] memory sharesBps)
    {
        Challenge storage c = _challenge(challengeId);
        sharesBps = _effectiveShares(c);
        return (c.entryFee, c.prizePool, c.finalized, sharesBps);
    }

    /// @dev Stored shares, or winner-take-all when none were stored.
    function _effectiveShares(Challenge storage c) internal view returns (uint16[] memory shares) {
        if (c.prizeSharesBps.length == 0) {
            shares = new uint16[](1);
            shares[0] = 10_000; // == BPS, as a literal to avoid a truncating cast
            return shares;
        }
        shares = new uint16[](c.prizeSharesBps.length);
        for (uint256 i = 0; i < shares.length; ++i) {
            shares[i] = c.prizeSharesBps[i];
        }
    }

    /// @notice Cancel your challenge before anyone has entered:
    ///   the escape hatch for a mistyped vector, a wrong deadline
    ///   or a prize you can no longer fund. Only the creator, only
    ///   while submissions are still open, and only with zero
    ///   scored submissions — once a player has entered (and
    ///   maybe paid an entry fee) the challenge must run its
    ///   course to {finalize}, so a creator can never cancel
    ///   their way out of paying a winner.
    /// @dev Every contributor is refunded exactly what they put
    ///   in (creator seed and sponsor top-ups alike) and the
    ///   hidden-round bond returns to the creator, all as
    ///   claimable balances pulled with {claimPrize} — nobody is
    ///   pushed ETH, so a contributor whose address rejects
    ///   transfers cannot block the cancellation. With zero
    ///   submissions no entry fees exist, so contributions sum
    ///   to the pool to the wei. A season challenge detaches from
    ///   its season (swap-and-pop), so the season champion is
    ///   never left waiting on a challenge that will not settle.
    function cancelChallenge(uint256 challengeId) external {
        Challenge storage c = _challenge(challengeId);
        if (msg.sender != c.creator) revert NotChallengeCreator(challengeId);
        if (c.cancelled) revert ChallengeIsCancelled(challengeId);
        if (block.timestamp > c.deadline) revert ChallengeClosed(challengeId);
        if (c.submissions > 0) revert ChallengeHasSubmissions(challengeId);

        c.cancelled = true;
        for (uint256 i = 0; i < c.sponsors.length; ++i) {
            address contributor = c.sponsors[i];
            claimableOf[challengeId][contributor] += contributionOf[challengeId][contributor];
        }
        if (c.hiddenBond > 0) claimableOf[challengeId][c.creator] += c.hiddenBond;
        if (c.inSeason) {
            uint256[] storage ids = _seasons[c.seasonId].challengeIds;
            for (uint256 i = 0; i < ids.length; ++i) {
                if (ids[i] == challengeId) {
                    ids[i] = ids[ids.length - 1];
                    ids.pop();
                    break;
                }
            }
            c.inSeason = false;
        }
        emit ChallengeCancelled(challengeId, c.prizePool, c.hiddenBond);
    }

    /// @notice Whether a challenge was cancelled before entries
    ///   opened. A cancelled challenge accepts no submissions,
    ///   prizes or hidden rounds and never finalizes; its refunds
    ///   sit in {claimableOf}.
    function isCancelled(uint256 challengeId) external view returns (bool) {
        return _challenge(challengeId).cancelled;
    }

    /// @notice Split the prize pool into claimable balances. Anyone
    ///   may call this once the deadline has passed; it runs exactly
    ///   once, pays the leaderboard order the board already shows,
    ///   and never pushes ETH — winners pull with {claimPrize}, so
    ///   a winner whose address rejects transfers cannot block
    ///   anyone else's prize. A hidden-round challenge finalizes
    ///   only after reveal and complete hidden scoring (paying the
    ///   final board, bond back to the creator), or voids with
    ///   refunds if the reveal deadline passes unrevealed.
    /// @dev If fewer players scored than there are paid ranks, the
    ///   filled ranks' shares renormalize proportionally (two
    ///   players under a 50/30/20 split take 62.5/37.5), so the
    ///   whole pool is always paid to the people who showed up.
    ///   Integer-division dust goes to rank 1, so claimable always
    ///   sums to the pool to the wei. If the challenge belongs to a
    ///   season, championship points land in the same call (see
    ///   {_awardSeasonPoints}) — one settlement moment for prizes
    ///   and standings alike, and the once-only flag above is what
    ///   makes double-awarding impossible. With no players at all the
    ///   pool is claimable by the creator — entry fees cannot exist
    ///   without a scored submission, so this only ever returns
    ///   seed and sponsor money, which sponsors accept by topping
    ///   up a challenge nobody entered.
    function finalize(uint256 challengeId) external {
        Challenge storage c = _challenge(challengeId);
        if (c.cancelled) revert ChallengeIsCancelled(challengeId);
        if (block.timestamp <= c.deadline) revert ChallengeNotEnded(challengeId);
        if (c.finalized) revert AlreadyFinalized(challengeId);
        if (c.hiddenCommitment != bytes32(0) && !c.hiddenRevealed) {
            // The hidden round is part of the rules players entered
            // under: before the reveal deadline finalization waits,
            // after it the challenge voids rather than crowning a
            // public-only winner the creator chose by withholding.
            if (block.timestamp <= c.revealDeadline) revert HiddenNotRevealed(challengeId);
            _voidHiddenRound(challengeId, c);
            return;
        }
        if (c.hiddenRevealed && c.hiddenScoredCount != c.players.length) {
            revert HiddenScoringIncomplete(challengeId, c.hiddenScoredCount, c.players.length);
        }
        c.finalized = true;
        // Reveal happened and the field is settled: the creator's
        // bond comes back as a claimable balance, win or lose.
        if (c.hiddenBond > 0) claimableOf[challengeId][c.creator] += c.hiddenBond;

        uint256 pool = c.prizePool;
        (address[] memory ranked,) = _ranked(challengeId, c);
        if (ranked.length == 0) {
            if (pool > 0) claimableOf[challengeId][c.creator] += pool;
            emit ChallengeFinalized(challengeId, pool, 0);
            return;
        }

        uint16[] memory shares = _effectiveShares(c);
        uint256 paidRanks = ranked.length < shares.length ? ranked.length : shares.length;
        uint256 filledBps = 0;
        for (uint256 i = 0; i < paidRanks; ++i) {
            filledBps += shares[i];
        }
        uint256 assigned = 0;
        for (uint256 i = 0; i < paidRanks; ++i) {
            uint256 amount = (pool * shares[i]) / filledBps;
            claimableOf[challengeId][ranked[i]] += amount;
            assigned += amount;
        }
        // Dust from the divisions above: rank 1 takes the remainder
        // so no wei is stranded in the arena.
        if (assigned < pool) claimableOf[challengeId][ranked[0]] += pool - assigned;
        if (c.inSeason) _awardSeasonPoints(c.seasonId, challengeId, ranked);
        emit ChallengeFinalized(challengeId, pool, paidRanks);
    }

    /// @dev Void a challenge whose hidden vectors were never
    ///   revealed: no winner, no season points. Entry fees go back
    ///   to the players who paid them, the creator's reveal bond
    ///   splits equally among the players (dust to the first), and
    ///   the rest of the pool — seed and sponsor money — returns
    ///   to the creator, the same sponsor risk as a challenge
    ///   nobody entered. With no players, pool and bond both
    ///   return to the creator. Everything lands as claimable
    ///   balances; nobody is pushed ETH.
    function _voidHiddenRound(uint256 challengeId, Challenge storage c) internal {
        c.finalized = true;
        c.hiddenVoided = true;
        uint256 pool = c.prizePool;
        uint256 bond = c.hiddenBond;
        uint256 players = c.players.length;
        if (players == 0) {
            if (pool + bond > 0) claimableOf[challengeId][c.creator] += pool + bond;
        } else {
            uint256 bondShare = bond / players;
            for (uint256 i = 0; i < players; ++i) {
                claimableOf[challengeId][c.players[i]] += c.entryFee + bondShare;
            }
            claimableOf[challengeId][c.players[0]] += bond - bondShare * players;
            uint256 creatorShare = pool - c.entryFee * players;
            if (creatorShare > 0) claimableOf[challengeId][c.creator] += creatorShare;
        }
        emit HiddenRoundVoided(challengeId, bond, players);
        emit ChallengeFinalized(challengeId, pool, 0);
    }

    /// @dev Award championship points for a finalized season
    ///   challenge: the top {MAX_POINTS_RANK} finishers in final
    ///   leaderboard order earn {pointsForRank}, rank 1 also counts
    ///   a win. Called only from {finalize}, whose once-only flag
    ///   guarantees a challenge can never award twice. Points are
    ///   awarded whether or not the challenge carried a prize pool
    ///   — a free challenge is worth the same championship points
    ///   as a paid one.
    function _awardSeasonPoints(uint256 seasonId, uint256 challengeId, address[] memory ranked) internal {
        uint256 scoring = ranked.length < MAX_POINTS_RANK ? ranked.length : MAX_POINTS_RANK;
        for (uint256 i = 0; i < scoring; ++i) {
            uint256 points = pointsForRank(i + 1);
            seasonPointsOf[seasonId][ranked[i]] += points;
            if (i == 0) seasonWinsOf[seasonId][ranked[i]] += 1;
            emit SeasonPointsAwarded(seasonId, challengeId, ranked[i], i + 1, points);
        }
    }

    /// @notice Withdraw your prize for a finalized challenge.
    /// @dev Checks-effects-interactions: the balance is zeroed
    ///   before the transfer and a mutex guards reentry, so a
    ///   claiming contract cannot collect twice. If the transfer
    ///   itself fails the whole call reverts and the balance is
    ///   restored for a later retry.
    function claimPrize(uint256 challengeId) external {
        _challenge(challengeId);
        uint256 amount = claimableOf[challengeId][msg.sender];
        if (amount == 0) revert NothingToClaim(challengeId);
        if (_claimLock) revert ReentrantClaim();
        _claimLock = true;
        claimableOf[challengeId][msg.sender] = 0;
        (bool ok,) = msg.sender.call{value: amount}("");
        _claimLock = false;
        if (!ok) revert TransferFailed();
        emit PrizeClaimed(challengeId, msg.sender, amount);
    }

    /// @notice Open a season: a named series of your challenges
    ///   whose finishers earn championship points (see
    ///   {pointsForRank}). Attach challenges with {attachToSeason}
    ///   before anyone scores on them; points land when each
    ///   challenge finalizes, at the same settlement moment as its
    ///   prizes, so standings never move on provisional scores.
    /// @param title Human-readable season name.
    /// @param endsAt Unix time the season ends; attached challenges
    ///   must have deadlines at or before it.
    /// @return seasonId The new season's id (sequential from 0).
    function createSeason(string calldata title, uint256 endsAt) external returns (uint256 seasonId) {
        uint256 titleBytes = bytes(title).length;
        if (titleBytes == 0) revert EmptyTitle();
        if (titleBytes > MAX_TITLE_BYTES) revert TitleTooLong();
        if (endsAt <= block.timestamp) revert SeasonEndInPast();

        seasonId = _seasons.length;
        Season storage s = _seasons.push();
        s.creator = msg.sender;
        s.title = title;
        s.endsAt = endsAt;
        _creatorSeasons[msg.sender].push(seasonId);
        emit SeasonCreated(seasonId, s.creator, s.title, s.endsAt);
    }

    /// @notice Number of seasons ever created.
    function seasonCount() external view returns (uint256) {
        return _seasons.length;
    }

    /// @notice Season summary: creator, title, end time, and how
    ///   many challenges and players it holds so far.
    function getSeason(uint256 seasonId)
        external
        view
        returns (address creator, string memory title, uint256 endsAt, uint256 challenges, uint256 players)
    {
        Season storage s = _season(seasonId);
        return (s.creator, s.title, s.endsAt, s.challengeIds.length, s.players.length);
    }

    /// @notice Attach one of your challenges to one of your seasons.
    /// @dev Both must be yours: a season is its creator's series,
    ///   and nobody can draft someone else's challenge into it (or
    ///   someone else's season around their challenge). Attachment
    ///   closes once anyone has scored — players must know the
    ///   championship stakes before they enter, never after — and
    ///   the challenge deadline must fall inside the season window
    ///   so the series always settles before the season ends. A
    ///   challenge belongs to at most one season, forever.
    function attachToSeason(uint256 seasonId, uint256 challengeId) external {
        Season storage s = _season(seasonId);
        Challenge storage c = _challenge(challengeId);
        if (msg.sender != s.creator) revert NotSeasonCreator(seasonId);
        if (msg.sender != c.creator) revert NotChallengeCreator(challengeId);
        if (block.timestamp > s.endsAt) revert SeasonEnded(seasonId);
        if (c.cancelled) revert ChallengeIsCancelled(challengeId);
        if (c.inSeason) revert ChallengeAlreadyInSeason(challengeId);
        if (c.submissions > 0) revert ChallengeHasSubmissions(challengeId);
        // A hidden round settles at its reveal deadline, not the
        // submission deadline, so that is what must fit the season.
        uint256 settlesBy = c.hiddenCommitment != bytes32(0) ? c.revealDeadline : c.deadline;
        if (settlesBy > s.endsAt) revert DeadlineAfterSeasonEnd(challengeId);
        if (s.challengeIds.length >= MAX_SEASON_CHALLENGES) revert SeasonFull(seasonId);

        c.inSeason = true;
        c.seasonId = seasonId;
        s.challengeIds.push(challengeId);
        emit ChallengeAttachedToSeason(seasonId, challengeId);
    }

    /// @notice Championship points for a finishing rank in a season
    ///   challenge: 25/18/15/12/10/8/6/4/2/1 for ranks 1-10, zero
    ///   beyond. The steep top rewards winning, the long tail keeps
    ///   consistent top-10 finishes worth chasing, and a fixed table
    ///   (not a share of anything) means every season challenge is
    ///   worth the same — no creator can inflate their series.
    ///   Rank 0 (never scored) earns nothing.
    function pointsForRank(uint256 rank) public pure returns (uint256) {
        if (rank == 1) return 25;
        if (rank == 2) return 18;
        if (rank == 3) return 15;
        if (rank == 4) return 12;
        if (rank == 5) return 10;
        if (rank == 6) return 8;
        if (rank == 7) return 6;
        if (rank == 8) return 4;
        if (rank == 9) return 2;
        if (rank == 10) return 1;
        return 0;
    }

    /// @dev Add a player to a season's registry on their first
    ///   scored submission in any of its challenges. Later scores
    ///   (same or another challenge) find the index already set and
    ///   keep the original position — registry order is the final
    ///   standings tie-break, so it must never move.
    function _registerSeasonPlayer(uint256 seasonId, address player) internal {
        if (_seasonPlayerIndex[seasonId][player] != 0) return;
        Season storage s = _seasons[seasonId];
        s.players.push(player);
        _seasonPlayerIndex[seasonId][player] = s.players.length; // 1-based
    }

    /// @notice How many distinct players have scored in a season.
    function seasonPlayerCount(uint256 seasonId) external view returns (uint256) {
        return _season(seasonId).players.length;
    }

    /// @notice Season players in first-score order, paged like
    ///   {getPlayers}: empty page past the end, limit clamped.
    function getSeasonPlayers(uint256 seasonId, uint256 offset, uint256 limit)
        external
        view
        returns (address[] memory page)
    {
        address[] storage players = _season(seasonId).players;
        uint256 count = _pageSize(players.length, offset, limit);
        page = new address[](count);
        for (uint256 i = 0; i < count; ++i) {
            page[i] = players[offset + i];
        }
    }

    /// @notice Season standings: players ranked by championship
    ///   points, most first. Ties break toward more challenge wins,
    ///   then toward whoever scored in the season first — a total
    ///   order, so the board is identical for every reader. Paged
    ///   like {getPlayers}; offset 0 with a small limit is top-N.
    ///   Players who have scored but earned no points yet are on
    ///   the board too, below everyone with points.
    /// @dev Sorting happens in memory inside this view, exactly
    ///   like {leaderboard}: `submit` and `finalize` stay O(1) in
    ///   the player count and the sort cost falls on the reader.
    function seasonStandings(uint256 seasonId, uint256 offset, uint256 limit)
        external
        view
        returns (address[] memory players, uint256[] memory points, uint256[] memory wins)
    {
        Season storage s = _season(seasonId);
        uint256 total = s.players.length;
        uint256 count = _pageSize(total, offset, limit);
        players = new address[](count);
        points = new uint256[](count);
        wins = new uint256[](count);
        if (count == 0) return (players, points, wins);

        (address[] memory ranked, uint256[] memory rankedPoints, uint256[] memory rankedWins) =
            _seasonRanked(seasonId, s);
        for (uint256 i = 0; i < count; ++i) {
            players[i] = ranked[offset + i];
            points[i] = rankedPoints[offset + i];
            wins[i] = rankedWins[offset + i];
        }
    }

    /// @dev Every season player in standings order. Insertion sort
    ///   over parallel arrays, carrying each player's registry
    ///   index for the final tie-break.
    function _seasonRanked(uint256 seasonId, Season storage s)
        internal
        view
        returns (address[] memory ranked, uint256[] memory rankedPoints, uint256[] memory rankedWins)
    {
        uint256 total = s.players.length;
        ranked = new address[](total);
        rankedPoints = new uint256[](total);
        rankedWins = new uint256[](total);
        uint256[] memory rankedIndex = new uint256[](total);
        for (uint256 i = 0; i < total; ++i) {
            address player = s.players[i];
            ranked[i] = player;
            rankedPoints[i] = seasonPointsOf[seasonId][player];
            rankedWins[i] = seasonWinsOf[seasonId][player];
            rankedIndex[i] = i;
        }
        for (uint256 i = 1; i < total; ++i) {
            address player = ranked[i];
            uint256 points = rankedPoints[i];
            uint256 wins = rankedWins[i];
            uint256 index = rankedIndex[i];
            uint256 j = i;
            while (
                j > 0
                    && _seasonRanksBefore(
                        points, wins, index, rankedPoints[j - 1], rankedWins[j - 1], rankedIndex[j - 1]
                    )
            ) {
                ranked[j] = ranked[j - 1];
                rankedPoints[j] = rankedPoints[j - 1];
                rankedWins[j] = rankedWins[j - 1];
                rankedIndex[j] = rankedIndex[j - 1];
                --j;
            }
            ranked[j] = player;
            rankedPoints[j] = points;
            rankedWins[j] = wins;
            rankedIndex[j] = index;
        }
    }

    /// @dev Strict standings order: more points first, more wins
    ///   breaks a points tie, earlier registry position breaks a
    ///   wins tie. Registry positions are unique per season, so no
    ///   two players ever compare equal.
    function _seasonRanksBefore(
        uint256 pointsA,
        uint256 winsA,
        uint256 indexA,
        uint256 pointsB,
        uint256 winsB,
        uint256 indexB
    ) internal pure returns (bool) {
        if (pointsA != pointsB) return pointsA > pointsB;
        if (winsA != winsB) return winsA > winsB;
        return indexA < indexB;
    }

    /// @notice One player's season standing without reading the
    ///   whole board: 1-based rank in standings order, their points
    ///   and wins, and how many points they trail the leader by (0
    ///   for the leader). A player who has never scored in the
    ///   season gets rank 0.
    /// @dev Counts how many players rank strictly before this one,
    ///   the same O(players) shape as {rankOf} — no sort needed for
    ///   a single standing.
    function seasonRankOf(uint256 seasonId, address player)
        external
        view
        returns (uint256 rank, uint256 points, uint256 wins, uint256 gapToLeader)
    {
        Season storage s = _season(seasonId);
        uint256 indexPlusOne = _seasonPlayerIndex[seasonId][player];
        if (indexPlusOne == 0) return (0, 0, 0, 0);
        points = seasonPointsOf[seasonId][player];
        wins = seasonWinsOf[seasonId][player];
        uint256 leaderPoints;
        (rank, leaderPoints) = _seasonRankAndLeader(seasonId, s, points, wins, indexPlusOne - 1);
        gapToLeader = leaderPoints - points;
    }

    /// @dev The counting loop behind {seasonRankOf}, in its own
    ///   frame: rank is 1 plus everyone strictly ahead, and the
    ///   leader's points are the board maximum.
    function _seasonRankAndLeader(uint256 seasonId, Season storage s, uint256 points, uint256 wins, uint256 index)
        internal
        view
        returns (uint256 rank, uint256 leaderPoints)
    {
        rank = 1;
        leaderPoints = points;
        for (uint256 i = 0; i < s.players.length; ++i) {
            if (i == index) continue;
            address other = s.players[i];
            uint256 otherPoints = seasonPointsOf[seasonId][other];
            if (otherPoints > leaderPoints) leaderPoints = otherPoints;
            if (_seasonRanksBefore(otherPoints, seasonWinsOf[seasonId][other], i, points, wins, index)) {
                ++rank;
            }
        }
    }

    /// @notice The season champion: standings leader once the title
    ///   is actually decided. `decided` is true only after the
    ///   season has ended AND every attached challenge has been
    ///   finalized — until then an unfinalized challenge can still
    ///   move the board, so the leader is provisional and clients
    ///   must not crown anyone. A decided season nobody scored in
    ///   has champion `address(0)`.
    function seasonChampion(uint256 seasonId) external view returns (address champion, uint256 points, bool decided) {
        Season storage s = _season(seasonId);
        decided = block.timestamp > s.endsAt;
        for (uint256 i = 0; decided && i < s.challengeIds.length; ++i) {
            if (!_challenges[s.challengeIds[i]].finalized) decided = false;
        }
        if (s.players.length == 0) return (address(0), 0, decided);
        (address[] memory ranked, uint256[] memory rankedPoints,) = _seasonRanked(seasonId, s);
        return (ranked[0], rankedPoints[0], decided);
    }

    /// @notice Which season a challenge belongs to, if any.
    ///   `seasonId` is meaningful only when `inSeason` is true.
    function seasonOfChallenge(uint256 challengeId) external view returns (bool inSeason, uint256 seasonId) {
        Challenge storage c = _challenge(challengeId);
        return (c.inSeason, c.seasonId);
    }

    /// @notice A season's challenges in attach order, paged like
    ///   {getPlayers}: empty page past the end, limit clamped.
    function getSeasonChallenges(uint256 seasonId, uint256 offset, uint256 limit)
        external
        view
        returns (uint256[] memory page)
    {
        uint256[] storage ids = _season(seasonId).challengeIds;
        uint256 count = _pageSize(ids.length, offset, limit);
        page = new uint256[](count);
        for (uint256 i = 0; i < count; ++i) {
            page[i] = ids[offset + i];
        }
    }

    /// @dev One measured `staticcall` against the public vectors,
    ///   reverting with the specific failure. Submission scoring is
    ///   all-or-nothing, so any vector failure kills the submission.
    function _runVector(Challenge storage c, address solution, uint256 vector) internal view returns (uint256 used) {
        uint8 status;
        (status, used) = _measureVector(solution, c.inputs[vector], c.expectedReturnHashes[vector], c.gasCapPerVector);
        if (status == 3) revert ReturnTooLarge(vector);
        if (status == 1) revert VectorFailed(vector);
        if (status == 2) revert WrongAnswer(vector);
    }

    /// @dev The measured call itself, reporting instead of
    ///   reverting: status 0 = correct, 1 = call failed (revert or
    ///   out of gas under the cap), 2 = wrong answer, 3 = returndata
    ///   over {MAX_RETURN_BYTES}. Hidden scoring needs the report
    ///   form — a hidden failure disqualifies one player, it must
    ///   not revert the scoring transaction. The returndata size
    ///   is checked before copying so a solution returning
    ///   megabytes cannot make the arena pay unbounded copy gas
    ///   beyond the vector's cap.
    function _measureVector(address solution, bytes memory input, bytes32 expectedReturnHash, uint256 gasCap)
        internal
        view
        returns (uint8 status, uint256 used)
    {
        bytes memory callData = abi.encodeCall(ISolution.solve, (input));
        bool ok;
        bool tooLarge;
        bytes memory returnData;
        // Pre-expand memory past the largest returndata copy
        // before the snapshot: otherwise the measured delta
        // includes memory-expansion gas that depends on what
        // the caller allocated earlier in the call, and the
        // same solution would score a few gas differently via
        // {submit}, {practiceScore} and {practiceBreakdown}.
        // The expansion is paid once, outside the measurement;
        // the copy itself stays inside it, identically for all.
        assembly {
            mstore(add(mload(0x40), add(MAX_RETURN_BYTES, 0x20)), 0)
        }
        uint256 before = gasleft();
        assembly {
            ok := staticcall(gasCap, solution, add(callData, 0x20), mload(callData), 0, 0)
            let size := returndatasize()
            if gt(size, MAX_RETURN_BYTES) {
                // Signal oversized returndata through a sentinel the
                // caller turns into a status; copying it first is
                // exactly what this check exists to avoid.
                returnData := 0
                tooLarge := 1
            }
            if iszero(gt(size, MAX_RETURN_BYTES)) {
                returnData := mload(0x40)
                mstore(returnData, size)
                returndatacopy(add(returnData, 0x20), 0, size)
                mstore(0x40, add(add(returnData, 0x20), size))
            }
        }
        used = before - gasleft();
        if (tooLarge) return (3, used);
        if (!ok) return (1, used);
        if (keccak256(returnData) != expectedReturnHash) return (2, used);
        return (0, used);
    }

    /// @notice Number of challenges ever created.
    function challengeCount() external view returns (uint256) {
        return _challenges.length;
    }

    /// @notice Challenge summary without the vector arrays (see
    ///   {getVector} for those).
    function getChallenge(uint256 challengeId)
        external
        view
        returns (
            address creator,
            string memory title,
            uint256 vectors,
            uint256 gasCapPerVector,
            uint256 deadline,
            address leader,
            uint256 bestScore,
            uint256 submissions
        )
    {
        Challenge storage c = _challenge(challengeId);
        return
            (c.creator, c.title, c.inputs.length, c.gasCapPerVector, c.deadline, c.leader, c.bestScore, c.submissions);
    }

    /// @notice One test vector's input and expected return hash, so
    ///   players can reproduce scoring locally before submitting.
    function getVector(uint256 challengeId, uint256 vector)
        external
        view
        returns (bytes memory input, bytes32 expectedReturnHash)
    {
        Challenge storage c = _challenge(challengeId);
        return (c.inputs[vector], c.expectedReturnHashes[vector]);
    }

    /// @notice How many distinct players have scored on a challenge.
    function playerCount(uint256 challengeId) external view returns (uint256) {
        return _challenge(challengeId).players.length;
    }

    /// @notice How many distinct contributors a challenge's pool
    ///   has (creator seed counts as the first when present).
    function sponsorCount(uint256 challengeId) external view returns (uint256) {
        return _challenge(challengeId).sponsors.length;
    }

    /// @notice Pool contributors in first-contribution order, one
    ///   page at a time; amounts are in {contributionOf}.
    function getSponsors(uint256 challengeId, uint256 offset, uint256 limit)
        external
        view
        returns (address[] memory page)
    {
        address[] storage sponsors = _challenge(challengeId).sponsors;
        uint256 count = _pageSize(sponsors.length, offset, limit);
        page = new address[](count);
        for (uint256 i = 0; i < count; ++i) {
            page[i] = sponsors[offset + i];
        }
    }

    /// @notice Players in first-submission order, one page at a time.
    /// @dev `offset` past the end and `limit` 0 both return an empty
    ///   page rather than reverting, so clients can page until empty.
    function getPlayers(uint256 challengeId, uint256 offset, uint256 limit)
        external
        view
        returns (address[] memory page)
    {
        address[] storage players = _challenge(challengeId).players;
        uint256 count = _pageSize(players.length, offset, limit);
        page = new address[](count);
        for (uint256 i = 0; i < count; ++i) {
            page[i] = players[offset + i];
        }
    }

    /// @notice How many scored submissions a challenge has recorded.
    ///   Always equals the `submissions` count in {getChallenge}.
    function historyCount(uint256 challengeId) external view returns (uint256) {
        return _challenge(challengeId).history.length;
    }

    /// @notice One history entry by index (0 = first submission).
    ///   Reverts with an out-of-bounds panic for a bad index, like
    ///   any array read; use {historyCount} to bound it.
    function getSubmission(uint256 challengeId, uint256 index) external view returns (Submission memory) {
        return _challenge(challengeId).history[index];
    }

    /// @notice Submission history in chronological order, paged like
    ///   {getPlayers}: empty page past the end, limit clamped.
    function getHistory(uint256 challengeId, uint256 offset, uint256 limit)
        external
        view
        returns (Submission[] memory page)
    {
        Submission[] storage history = _challenge(challengeId).history;
        uint256 count = _pageSize(history.length, offset, limit);
        page = new Submission[](count);
        for (uint256 i = 0; i < count; ++i) {
            page[i] = history[offset + i];
        }
    }

    /// @notice The leaderboard: players ranked by best score, lowest
    ///   first, ties broken by who set their best earliest. Once a
    ///   hidden round completes, the board shows final scores
    ///   (public + hidden) and disqualified players drop off it
    ///   entirely. Paged like {getPlayers}; `offset` 0 with a
    ///   small limit is top-N.
    /// @dev Sorting happens in memory inside this view, so `submit`
    ///   stays O(1) and the sort cost falls on whoever reads the
    ///   board (free via eth_call). Insertion sort is O(n^2) in the
    ///   player count — fine for reading, and the reason this is a
    ///   view and never called from a state-changing path.
    function leaderboard(uint256 challengeId, uint256 offset, uint256 limit)
        external
        view
        returns (address[] memory players, uint256[] memory scores)
    {
        Challenge storage c = _challenge(challengeId);
        (address[] memory ranked, uint256[] memory rankedScores) = _ranked(challengeId, c);
        uint256 count = _pageSize(ranked.length, offset, limit);
        players = new address[](count);
        scores = new uint256[](count);
        if (count == 0) return (players, scores);

        for (uint256 i = 0; i < count; ++i) {
            players[i] = ranked[offset + i];
            scores[i] = rankedScores[offset + i];
        }
    }

    /// @dev Every player in leaderboard order with their score:
    ///   public best normally, final score (qualified players
    ///   only) once a hidden round completes. Shared by
    ///   {leaderboard} (a view) and prize finalization, which must
    ///   pay exactly the order the board shows — one
    ///   implementation, so the two can never disagree. Ties break
    ///   toward whoever set their public best earliest in both
    ///   modes.
    function _ranked(uint256 challengeId, Challenge storage c)
        internal
        view
        returns (address[] memory ranked, uint256[] memory rankedScores)
    {
        bool finalBoard = _hiddenComplete(c);
        uint256 total = 0;
        for (uint256 i = 0; i < c.players.length; ++i) {
            if (finalBoard && disqualifiedOf[challengeId][c.players[i]]) continue;
            ++total;
        }
        ranked = new address[](total);
        rankedScores = new uint256[](total);
        uint256[] memory rankedSeqs = new uint256[](total);
        uint256 filled = 0;
        for (uint256 i = 0; i < c.players.length; ++i) {
            address player = c.players[i];
            if (finalBoard && disqualifiedOf[challengeId][player]) continue;
            ranked[filled] = player;
            rankedScores[filled] = finalBoard ? finalScoreOf[challengeId][player] : bestOf[challengeId][player];
            rankedSeqs[filled] = _bestSeq[challengeId][player];
            ++filled;
        }
        for (uint256 i = 1; i < total; ++i) {
            address player = ranked[i];
            uint256 score = rankedScores[i];
            uint256 seq = rankedSeqs[i];
            uint256 j = i;
            while (j > 0 && _ranksBefore(score, seq, rankedScores[j - 1], rankedSeqs[j - 1])) {
                ranked[j] = ranked[j - 1];
                rankedScores[j] = rankedScores[j - 1];
                rankedSeqs[j] = rankedSeqs[j - 1];
                --j;
            }
            ranked[j] = player;
            rankedScores[j] = score;
            rankedSeqs[j] = seq;
        }
    }

    /// @notice One player's standing without reading the whole board:
    ///   1-based rank in leaderboard order, their score, and how
    ///   much gas they must shave to match the leader (0 for the
    ///   leader). A player who has never scored gets rank 0, score
    ///   0 — and so does a player disqualified by a completed
    ///   hidden round, whose standing then reads final scores.
    /// @dev Counts how many players rank strictly before this one —
    ///   O(players) in a view, no sort needed for a single standing.
    function rankOf(uint256 challengeId, address player)
        external
        view
        returns (uint256 rank, uint256 score, uint256 gapToLeader)
    {
        return _rankOf(challengeId, _challenge(challengeId), player);
    }

    /// @dev {rankOf} against an already-loaded challenge, shared
    ///   with {playerProfile} so a profile can never disagree with
    ///   the board a client renders from {rankOf}.
    function _rankOf(uint256 challengeId, Challenge storage c, address player)
        internal
        view
        returns (uint256 rank, uint256 score, uint256 gapToLeader)
    {
        bool finalBoard = _hiddenComplete(c);
        score = finalBoard ? finalScoreOf[challengeId][player] : bestOf[challengeId][player];
        if (score == 0) return (0, 0, 0);
        uint256 seq = _bestSeq[challengeId][player];
        uint256 leaderScore = score;
        rank = 1;
        for (uint256 i = 0; i < c.players.length; ++i) {
            address other = c.players[i];
            if (other == player) continue;
            if (finalBoard && disqualifiedOf[challengeId][other]) continue;
            uint256 otherScore = finalBoard ? finalScoreOf[challengeId][other] : bestOf[challengeId][other];
            if (otherScore < leaderScore) leaderScore = otherScore;
            if (_ranksBefore(otherScore, _bestSeq[challengeId][other], score, seq)) {
                ++rank;
            }
        }
        gapToLeader = score - leaderScore;
    }

    /// @notice A player's whole arena record in one call: entered,
    ///   submissions, currently leading, wins, podiums,
    ///   disqualifications and unclaimed wei. Ranks read the board
    ///   that counts per challenge (final scores once a hidden
    ///   round completes, so a disqualified overfitter's public
    ///   lead never counts as leading or as a win), and a voided
    ///   challenge crowns nobody. An address that never scored
    ///   gets an all-zero profile, not a revert.
    /// @dev Walks the player's entered challenges inside the view;
    ///   cost falls on the reader, like {leaderboard}.
    function playerProfile(address player) external view returns (PlayerProfile memory profile) {
        uint256[] storage entered = _playerChallenges[player];
        profile.entered = entered.length;
        profile.submissions = submissionsOf[player];
        for (uint256 i = 0; i < entered.length; ++i) {
            uint256 challengeId = entered[i];
            Challenge storage c = _challenges[challengeId];
            if (disqualifiedOf[challengeId][player]) ++profile.disqualifications;
            profile.claimable += claimableOf[challengeId][player];
            (uint256 rank,,) = _rankOf(challengeId, c, player);
            if (rank == 0) continue;
            if (c.finalized) {
                if (!c.hiddenVoided && rank == 1) ++profile.wins;
                if (!c.hiddenVoided && rank <= 3) ++profile.podiums;
            } else if (!c.cancelled && rank == 1) {
                ++profile.leading;
            }
        }
    }

    /// @notice A creator's whole arena record in one call:
    ///   challenges and seasons published, how many are open,
    ///   awaiting finalization, finalized or cancelled, what the
    ///   creator put into their own pools, and unclaimed wei
    ///   sitting on their challenges (returned bonds, cancellation
    ///   refunds, no-player pools). The counts partition the
    ///   challenges: open + awaitingFinalization + finalized +
    ///   cancelled always equals the total. An address that never
    ///   created anything gets an all-zero profile.
    function creatorProfile(address creator) external view returns (CreatorProfile memory profile) {
        uint256[] storage created = _creatorChallenges[creator];
        profile.challenges = created.length;
        profile.seasons = _creatorSeasons[creator].length;
        for (uint256 i = 0; i < created.length; ++i) {
            uint256 challengeId = created[i];
            Challenge storage c = _challenges[challengeId];
            profile.totalContributed += contributionOf[challengeId][creator];
            profile.claimable += claimableOf[challengeId][creator];
            if (c.cancelled) {
                ++profile.cancelled;
            } else if (c.finalized) {
                ++profile.finalized;
            } else if (block.timestamp <= c.deadline) {
                ++profile.open;
            } else {
                ++profile.awaitingFinalization;
            }
        }
    }

    /// @notice How many challenges a creator has published.
    function creatorChallengeCount(address creator) external view returns (uint256) {
        return _creatorChallenges[creator].length;
    }

    /// @notice A creator's challenges in creation order, paged
    ///   like {getPlayers}: empty page past the end, limit clamped.
    function getCreatorChallenges(address creator, uint256 offset, uint256 limit)
        external
        view
        returns (uint256[] memory page)
    {
        return _pageIds(_creatorChallenges[creator], offset, limit);
    }

    /// @notice How many seasons a creator has opened.
    function creatorSeasonCount(address creator) external view returns (uint256) {
        return _creatorSeasons[creator].length;
    }

    /// @notice A creator's seasons in creation order, paged like
    ///   {getCreatorChallenges}.
    function getCreatorSeasons(address creator, uint256 offset, uint256 limit)
        external
        view
        returns (uint256[] memory page)
    {
        return _pageIds(_creatorSeasons[creator], offset, limit);
    }

    /// @notice How many distinct challenges a player has entered
    ///   (first scored submission in each; improvements do not
    ///   re-enter). Zero for an address that never scored.
    function playerChallengeCount(address player) external view returns (uint256) {
        return _playerChallenges[player].length;
    }

    /// @notice Challenges a player entered, in first-entry order,
    ///   paged like {getCreatorChallenges}.
    function getPlayerChallenges(address player, uint256 offset, uint256 limit)
        external
        view
        returns (uint256[] memory page)
    {
        return _pageIds(_playerChallenges[player], offset, limit);
    }

    /// @notice Newest challenges first, paged: offset 0 is the
    ///   most recently created challenge. The discovery feed a
    ///   client renders on its home screen, straight from state.
    function recentChallenges(uint256 offset, uint256 limit) external view returns (uint256[] memory page) {
        uint256 total = _challenges.length;
        uint256 count = _pageSize(total, offset, limit);
        page = new uint256[](count);
        for (uint256 i = 0; i < count; ++i) {
            page[i] = total - 1 - offset - i;
        }
    }

    /// @notice Challenges accepting submissions right now, soonest
    ///   deadline first (ties by creation order), paged. Returns
    ///   the page plus the total open count so a client can render
    ///   "page 1 of N" from one call. A challenge is open exactly
    ///   when {submit} would accept an entry: not cancelled, not
    ///   finalized, and `block.timestamp <= deadline` (the deadline
    ///   second itself still counts, matching {submit}).
    /// @dev Scans and insertion-sorts in memory inside the view,
    ///   like {leaderboard}: the cost falls on the reader
    ///   (free via eth_call) and no state-changing path pays it.
    function openChallenges(uint256 offset, uint256 limit)
        external
        view
        returns (uint256[] memory page, uint256 totalOpen)
    {
        uint256[] memory open = new uint256[](_challenges.length);
        for (uint256 i = 0; i < _challenges.length; ++i) {
            Challenge storage c = _challenges[i];
            if (!c.cancelled && !c.finalized && block.timestamp <= c.deadline) {
                open[totalOpen] = i;
                ++totalOpen;
            }
        }
        for (uint256 i = 1; i < totalOpen; ++i) {
            uint256 id = open[i];
            uint256 deadline = _challenges[id].deadline;
            uint256 j = i;
            while (j > 0 && _challenges[open[j - 1]].deadline > deadline) {
                open[j] = open[j - 1];
                --j;
            }
            open[j] = id;
        }
        uint256 count = _pageSize(totalOpen, offset, limit);
        page = new uint256[](count);
        for (uint256 i = 0; i < count; ++i) {
            page[i] = open[offset + i];
        }
    }

    /// @dev One page of a stored id list.
    function _pageIds(uint256[] storage ids, uint256 offset, uint256 limit)
        internal
        view
        returns (uint256[] memory page)
    {
        uint256 count = _pageSize(ids.length, offset, limit);
        page = new uint256[](count);
        for (uint256 i = 0; i < count; ++i) {
            page[i] = ids[offset + i];
        }
    }

    /// @dev Strict ranking order: lower score first, earlier best
    ///   breaks a tie. Sequence numbers are unique per challenge, so
    ///   the order is total — no two players ever compare equal.
    function _ranksBefore(uint256 scoreA, uint256 seqA, uint256 scoreB, uint256 seqB) internal pure returns (bool) {
        return scoreA < scoreB || (scoreA == scoreB && seqA < seqB);
    }

    /// @dev Entries in the page starting at `offset`: at most `limit`
    ///   (clamped to {MAX_PAGE}) and never past `total`.
    function _pageSize(uint256 total, uint256 offset, uint256 limit) internal pure returns (uint256) {
        if (offset >= total || limit == 0) return 0;
        if (limit > MAX_PAGE) limit = MAX_PAGE;
        uint256 remaining = total - offset;
        return limit < remaining ? limit : remaining;
    }

    /// @dev Storage pointer to a challenge, reverting for unknown ids
    ///   so every entry point reports them the same way.
    function _challenge(uint256 challengeId) internal view returns (Challenge storage c) {
        if (challengeId >= _challenges.length) revert UnknownChallenge(challengeId);
        c = _challenges[challengeId];
    }

    /// @dev Storage pointer to a season, reverting for unknown ids
    ///   so every entry point reports them the same way.
    function _season(uint256 seasonId) internal view returns (Season storage s) {
        if (seasonId >= _seasons.length) revert UnknownSeason(seasonId);
        s = _seasons[seasonId];
    }
}
