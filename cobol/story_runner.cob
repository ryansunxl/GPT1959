*> story_runner: the interactive GPT1959 Halloween story (task 11.2).
*>
*> Loads the Weights_File, the Vocab_File and a Story_Graph_File, validates
*> the graph, then plays it: each node's text is shown, the player picks a
*> numbered choice, the model writes a short continuation, and the story
*> moves to the choice's target node. At an ending the player can restart
*> (R) or quit (Q).
*>
*> Usage: bin/story_runner [weights-path [vocab-path [story-path]]]
*>        defaults: weights/weights.bin, data/vocab.txt, story/halloween.story
*>        Exit code 0 on a normal quit (including end of input), 1 on any
*>        load or validation error.
*>
*> STORY_GRAPH_FILE (design.md): one directive per line, blank lines ignored.
*>   START <id>                     once; names the start node
*>   NODE <id>                      begins a node (id 1-16 characters)
*>   END                            marks the current node as an ending
*>   TEXT <text>                    node text; repeated lines are joined
*>   CHOICE <n> <target-id> <text>  choice n (1, 2, 3 in order)
*> Validation (Req 8.2) stops with RETURN-CODE 1 and a message naming the
*> node for: an undefined START node, a CHOICE whose target is not defined,
*> a non-ending node with fewer than 2 or more than 3 choices, and other
*> malformed lines (duplicate node, CHOICE on an ending node, wrong choice
*> number, unknown directive, over-long id or text).
*>
*> CONTEXT AND SETTINGS (Req 8.5, 7.4, 7.6)
*>   The context is the recent story as tokens: each node text when it is
*>   shown, the chosen option text, and the generated continuation.
*>   SR-CONTEXT-WINDOW (default 128) caps the context: the window
*>   is W = min(SR-CONTEXT-WINDOW, seq_len), and only the last W tokens are
*>   kept. Before each generation the prompt is cut to its last
*>   W - SR-MAX-NEW tokens (at least 1), so prompt plus continuation stays
*>   within W and every forward pass runs on at most W tokens. Staying
*>   within W also keeps the KV cache valid for every new token (a window
*>   that slides past seq_len forces full forward passes). With the KV
*>   cache Tiny (W = 64) runs at about 0.07 s/token, well under the
*>   1 s/token target of Req 7.6; Small (W = 128) at about 3 s/token.
*>   SR-MAX-NEW (default 32) is the continuation length per choice.
*>   The sampler keeps its defaults (seed 1959, temperature 0.8). The PRNG is
*>   seeded once and continues across restarts; design.md does not ask for
*>   a reseed. A restart clears the context.
*>   The sampler never picks <unk> (SMP-BAN-UNK = 'Y'). <unk> can still come
*>   from out-of-vocabulary words in the story text; it is displayed as
*>   "..." (TOK-UNK-SUBST = 'Y').
*>
*> OUTPUT is wrapped to 80 columns (Req 8.9). Story text and choices are
*> wrapped here; the streamed continuation uses SMP-WRAP-WIDTH 79 because
*> SMP-EMIT ends a wrapped line with a trailing space (79 + 1 = 80).
*>
*> INPUT: gcobol's ACCEPT returns spaces at end of input, which looks like
*> an empty line, so choices are read from /dev/stdin as a LINE SEQUENTIAL
*> file, whose AT END is reliable; at end of input the runner quits with
*> RETURN-CODE 0. If /dev/stdin cannot be opened, ACCEPT is used instead and
*> 5 empty inputs in a row count as end of input. "Q" at a choice prompt
*> also quits.
IDENTIFICATION DIVISION.
PROGRAM-ID. STORY-RUNNER.
ENVIRONMENT DIVISION.
INPUT-OUTPUT SECTION.
FILE-CONTROL.
    COPY "loader-sel.cpy".
    COPY "tokenizer-sel.cpy".
    SELECT SR-STORY-FILE ASSIGN TO SR-STORY-PATH
        ORGANIZATION IS LINE SEQUENTIAL
        FILE STATUS IS SR-STORY-STATUS.
    SELECT SR-IN-FILE ASSIGN TO SR-IN-PATH
        ORGANIZATION IS LINE SEQUENTIAL
        FILE STATUS IS SR-IN-STATUS.
DATA DIVISION.
FILE SECTION.
FD  SR-STORY-FILE.
01  SR-STORY-REC         PIC X(256).
FD  SR-IN-FILE.
01  SR-IN-REC            PIC X(256).
COPY "tokenizer-fd.cpy".
*> loader-ws.cpy also opens WORKING-STORAGE SECTION.
COPY "loader-ws.cpy".
COPY "tokenizer-ws.cpy".
COPY "mathops-ws.cpy".
COPY "forward-ws.cpy".
COPY "sampler-ws.cpy".

*> Settings (see the header comment).
01 SR-CONTEXT-WINDOW     PIC 9(4) COMP-5 VALUE 128.
01 SR-MAX-NEW            PIC 9(4) COMP-5 VALUE 32.
01 SR-WIDTH              PIC 9(4) COMP-5 VALUE 80.

*> Paths and arguments.
01 SR-STORY-PATH         PIC X(256) VALUE "story/halloween.story".
01 SR-STORY-STATUS       PIC XX.
01 SR-IN-PATH            PIC X(64) VALUE "/dev/stdin".
01 SR-IN-STATUS          PIC XX.
01 SR-ARGS               PIC X(1024).
01 SR-ARG-WEIGHTS        PIC X(256).
01 SR-ARG-VOCAB          PIC X(256).
01 SR-ARG-STORY          PIC X(256).

*> Story graph (design.md layout). NODE-TLEN holds the used length of
*> NODE-TEXT.
01 WS-STORY.
   05 START-NODE         PIC X(16).
   05 NODE-ENTRY OCCURS 64 TIMES.
      10 NODE-ID         PIC X(16).
      10 NODE-TEXT       PIC X(2048).
      10 IS-ENDING       PIC X VALUE 'N'.
      10 NUM-CHOICES     PIC 9.
      10 CHOICE-ENTRY OCCURS 3 TIMES.
         15 CHOICE-TARGET PIC X(16).
         15 CHOICE-TEXT   PIC X(256).
01 SR-TLEN-TABLE.
   05 NODE-TLEN          PIC 9(4) COMP-5 OCCURS 64 TIMES.
01 SR-NODE-COUNT         PIC 9(4) COMP-5 VALUE 0.
01 SR-START-SEEN         PIC X VALUE 'N'.

*> Game state.
01 WS-GAME.
   05 CUR-NODE           PIC X(16).
   05 CONTEXT-TOKENS     PIC 9(9) COMP-5 OCCURS 128 TIMES.
   05 CONTEXT-LEN        PIC 9(9) COMP-5.
01 SR-CUR                PIC 9(4) COMP-5.
01 SR-START-IDX          PIC 9(4) COMP-5.
01 SR-WIN                PIC 9(4) COMP-5.
01 SR-PROMPT-KEEP        PIC 9(4) COMP-5.
01 SR-QUIT               PIC X VALUE 'N'.
01 SR-GAME-OVER          PIC X VALUE 'N'.
01 SR-VALID              PIC X.
01 SR-CHOICE             PIC 9(4) COMP-5.
01 SR-TOTAL-HS           PIC S9(18) COMP-5 VALUE 0.
01 SR-TOTAL-TOK          PIC 9(9) COMP-5 VALUE 0.
01 SR-TOTAL-UNK          PIC 9(9) COMP-5 VALUE 0.
01 SR-AVG-SEC            PIC 9(6)V9(4) VALUE 0.
01 SR-SHOW-AVG           PIC Z(5)9.999.

*> Input.
01 SR-IN-OPEN            PIC X VALUE 'N'.
01 SR-EOF                PIC X VALUE 'N'.
01 SR-EMPTY-RUN          PIC 9(4) COMP-5 VALUE 0.
01 SR-INPUT              PIC X(256).
01 SR-IN-FIRST           PIC 9(4) COMP-5.
01 SR-IN-LEN             PIC 9(4) COMP-5.

*> Story parsing scratch.
01 SR-STORY-EOF          PIC X VALUE 'N'.
01 SR-LINE               PIC X(256).
01 SR-LINE-LEN           PIC 9(4) COMP-5.
01 SR-LINE-NO            PIC 9(9) COMP-5 VALUE 0.
01 SR-POS                PIC 9(4) COMP-5.
01 SR-WSTART             PIC 9(4) COMP-5.
01 SR-WORD               PIC X(256).
01 SR-WORD-LEN           PIC 9(4) COMP-5.
01 SR-REST-LEN           PIC 9(4) COMP-5.
01 SR-TBUF               PIC X(2048).
01 SR-KEY                PIC X(16).
01 SR-FOUND              PIC 9(4) COMP-5.
01 SR-N                  PIC 9(4) COMP-5.
01 SR-C                  PIC 9(4) COMP-5.
01 SR-I                  PIC 9(9) COMP-5.
01 SR-J                  PIC 9(9) COMP-5.
01 SR-CH                 PIC X.
01 SR-ORD                PIC 9(4) COMP-5.
01 SR-TOKEN-IN           PIC 9(9) COMP-5.
01 SR-SHOW-NUM           PIC Z(8)9.
01 SR-SHOW-NUM2          PIC Z(8)9.

*> Word wrap: SR-WTEXT(1:SR-WTEXT-LEN) is printed in lines of at most
*> SR-WIDTH columns; the first line starts with SR-PFX1(1:SR-PFX1-LEN),
*> later lines with SR-PFX2(1:SR-PFX2-LEN).
01 SR-WTEXT              PIC X(4096).
01 SR-WTEXT-LEN          PIC 9(4) COMP-5.
01 SR-SCAN-MAX           PIC 9(4) COMP-5.
01 SR-PFX1               PIC X(8).
01 SR-PFX1-LEN           PIC 9(4) COMP-5.
01 SR-PFX2               PIC X(8).
01 SR-PFX2-LEN           PIC 9(4) COMP-5.
01 SR-LBUF               PIC X(160).
01 SR-LLEN               PIC 9(4) COMP-5.
01 SR-LHAS               PIC X.
01 SR-WP                 PIC 9(4) COMP-5.
01 SR-WS                 PIC 9(4) COMP-5.
01 SR-WL                 PIC 9(4) COMP-5.
01 SR-AVAIL              PIC 9(4) COMP-5.
01 SR-TAKE               PIC 9(4) COMP-5.

PROCEDURE DIVISION.
SR-MAIN.
    ACCEPT SR-ARGS FROM COMMAND-LINE
    MOVE SPACES TO SR-ARG-WEIGHTS SR-ARG-VOCAB SR-ARG-STORY
    UNSTRING SR-ARGS DELIMITED BY ALL SPACE
        INTO SR-ARG-WEIGHTS SR-ARG-VOCAB SR-ARG-STORY
    END-UNSTRING
    IF SR-ARG-WEIGHTS NOT = SPACES
        MOVE SR-ARG-WEIGHTS TO LDR-WEIGHTS-PATH
    END-IF
    IF SR-ARG-VOCAB NOT = SPACES
        MOVE SR-ARG-VOCAB TO TOK-VOCAB-PATH
    END-IF
    IF SR-ARG-STORY NOT = SPACES
        MOVE SR-ARG-STORY TO SR-STORY-PATH
    END-IF

    PERFORM LDR-LOAD
    PERFORM TOK-LOAD-VOCAB
    PERFORM SR-LOAD-STORY
    PERFORM SR-VALIDATE-STORY

    *> Settings for display and generation.
    MOVE 'Y' TO TOK-UNK-SUBST
    MOVE 'Y' TO SMP-BAN-UNK
    MOVE SR-MAX-NEW TO SMP-MAX-NEW
    COMPUTE SMP-WRAP-WIDTH = SR-WIDTH - 1
    IF SR-CONTEXT-WINDOW < HDR-SEQ-LEN
        MOVE SR-CONTEXT-WINDOW TO SR-WIN
    ELSE
        MOVE HDR-SEQ-LEN TO SR-WIN
    END-IF
    *> CONTEXT-TOKENS holds 128 entries.
    IF SR-WIN > 128
        MOVE 128 TO SR-WIN
    END-IF
    IF SR-WIN > SR-MAX-NEW
        COMPUTE SR-PROMPT-KEEP = SR-WIN - SR-MAX-NEW
    ELSE
        MOVE 1 TO SR-PROMPT-KEEP
    END-IF
    PERFORM SMP-INIT-PRNG

    OPEN INPUT SR-IN-FILE
    IF SR-IN-STATUS = "00"
        MOVE 'Y' TO SR-IN-OPEN
    END-IF

    PERFORM SR-BANNER
    PERFORM SR-PLAY UNTIL SR-QUIT = 'Y'

    DISPLAY " "
    IF SR-TOTAL-TOK > 0
        COMPUTE SR-AVG-SEC ROUNDED = SR-TOTAL-HS / (100 * SR-TOTAL-TOK)
        MOVE SR-AVG-SEC TO SR-SHOW-AVG
        MOVE SR-TOTAL-TOK TO SR-SHOW-NUM
        MOVE SR-TOTAL-UNK TO SR-SHOW-NUM2
        DISPLAY "Session: " FUNCTION TRIM(SR-SHOW-NUM)
                " tokens generated (" FUNCTION TRIM(SR-SHOW-NUM2)
                " shown as ...), average " FUNCTION TRIM(SR-SHOW-AVG)
                " s/token"
    END-IF
    DISPLAY "Farewell, and sleep well."
    IF SR-IN-OPEN = 'Y'
        CLOSE SR-IN-FILE
    END-IF
    MOVE 0 TO RETURN-CODE
    STOP RUN
    .

SR-BANNER.
    DISPLAY " "
    DISPLAY "==============================================================="
            "================="
    DISPLAY "                          G P T 1 9 5 9"
    DISPLAY "            THE HOUSE BEYOND THE WALL : A HALLOWEEN STORY"
    DISPLAY "      told by a small language model running in pure COBOL"
    DISPLAY "==============================================================="
            "================="
    MOVE SR-WIN TO SR-SHOW-NUM
    MOVE SR-MAX-NEW TO SR-SHOW-NUM2
    DISPLAY "Context window " FUNCTION TRIM(SR-SHOW-NUM) " tokens, "
            FUNCTION TRIM(SR-SHOW-NUM2) " new tokens per choice."
    DISPLAY "Enter the number of a choice, or Q to quit."
    .

*> ---------------------------------------------------------------------
*> One playthrough, from the start node to an ending (or quit).
SR-PLAY.
    MOVE 0 TO CONTEXT-LEN
    MOVE 'N' TO SR-GAME-OVER
    MOVE SR-START-IDX TO SR-CUR
    PERFORM UNTIL SR-GAME-OVER = 'Y' OR SR-QUIT = 'Y'
        MOVE NODE-ID(SR-CUR) TO CUR-NODE
        PERFORM SR-SHOW-NODE
        IF IS-ENDING(SR-CUR) = 'Y'
            DISPLAY " "
            DISPLAY "                        * * *   THE END   * * *"
            PERFORM SR-ASK-RESTART
        ELSE
            PERFORM SR-SHOW-CHOICES
            PERFORM SR-ASK-CHOICE
            IF SR-QUIT NOT = 'Y'
                PERFORM SR-TAKE-CHOICE
            END-IF
        END-IF
    END-PERFORM
    .

*> Show the current node's text and add it to the context.
SR-SHOW-NODE.
    DISPLAY " "
    MOVE SPACES TO SR-WTEXT
    MOVE NODE-TEXT(SR-CUR) TO SR-WTEXT
    MOVE NODE-TLEN(SR-CUR) TO SR-WTEXT-LEN
    MOVE 0 TO SR-PFX1-LEN SR-PFX2-LEN
    PERFORM SR-WRAP-PRINT
    PERFORM SR-CONTEXT-ADD-TEXT
    .

SR-SHOW-CHOICES.
    DISPLAY " "
    PERFORM VARYING SR-C FROM 1 BY 1 UNTIL SR-C > NUM-CHOICES(SR-CUR)
        MOVE SPACES TO SR-PFX1 SR-PFX2
        MOVE SR-C TO SR-SHOW-NUM
        STRING "  " FUNCTION TRIM(SR-SHOW-NUM) ". " DELIMITED BY SIZE
            INTO SR-PFX1
        END-STRING
        MOVE 5 TO SR-PFX1-LEN SR-PFX2-LEN
        PERFORM SR-LOAD-CHOICE-TEXT
        PERFORM SR-WRAP-PRINT
    END-PERFORM
    .

*> SR-WTEXT / SR-WTEXT-LEN = text of choice SR-C of node SR-CUR.
SR-LOAD-CHOICE-TEXT.
    MOVE SPACES TO SR-WTEXT
    MOVE CHOICE-TEXT(SR-CUR, SR-C) TO SR-WTEXT
    MOVE 256 TO SR-SCAN-MAX
    PERFORM SR-CALC-WLEN
    .

*> Read a choice number into SR-CHOICE, or set SR-QUIT.
SR-ASK-CHOICE.
    MOVE 'N' TO SR-VALID
    PERFORM UNTIL SR-VALID = 'Y' OR SR-QUIT = 'Y'
        MOVE NUM-CHOICES(SR-CUR) TO SR-SHOW-NUM
        DISPLAY " "
        DISPLAY "Your choice (1-" FUNCTION TRIM(SR-SHOW-NUM) "): "
            WITH NO ADVANCING
        PERFORM SR-READ-INPUT
        EVALUATE TRUE
            WHEN SR-EOF = 'Y'
                DISPLAY " "
                DISPLAY "(end of input)"
                MOVE 'Y' TO SR-QUIT
            WHEN SR-IN-LEN = 1
                MOVE SR-INPUT(SR-IN-FIRST:1) TO SR-CH
                COMPUTE SR-ORD = FUNCTION ORD(SR-CH)
                IF SR-CH = "Q" OR SR-CH = "q"
                    MOVE 'Y' TO SR-QUIT
                ELSE
                    IF SR-ORD >= 50 AND SR-ORD <= 49 + NUM-CHOICES(SR-CUR)
                        COMPUTE SR-CHOICE = SR-ORD - 49
                        MOVE 'Y' TO SR-VALID
                    END-IF
                END-IF
        END-EVALUATE
        IF SR-VALID = 'N' AND SR-QUIT = 'N'
            PERFORM SR-SHOW-VALID-CHOICES
        END-IF
    END-PERFORM
    .

*> Req 8.4: list the valid numbers.
SR-SHOW-VALID-CHOICES.
    IF SR-IN-LEN = 0
        DISPLAY "No choice entered." WITH NO ADVANCING
    ELSE
        *> Echo at most 20 characters so the line stays within 80 columns.
        IF SR-IN-LEN > 20
            MOVE 20 TO SR-IN-LEN
        END-IF
        DISPLAY "'" SR-INPUT(SR-IN-FIRST:SR-IN-LEN)
                "' is not a valid choice." WITH NO ADVANCING
    END-IF
    IF NUM-CHOICES(SR-CUR) = 2
        DISPLAY " Please enter 1 or 2."
    ELSE
        DISPLAY " Please enter 1, 2 or 3."
    END-IF
    .

*> Echo the choice, extend the context, generate, move to the target.
SR-TAKE-CHOICE.
    MOVE SR-CHOICE TO SR-C
    DISPLAY " "
    MOVE "> " TO SR-PFX1
    MOVE "  " TO SR-PFX2
    MOVE 2 TO SR-PFX1-LEN SR-PFX2-LEN
    PERFORM SR-LOAD-CHOICE-TEXT
    PERFORM SR-WRAP-PRINT
    PERFORM SR-CONTEXT-ADD-TEXT

    *> Prompt = last SR-PROMPT-KEEP context tokens, so the prompt plus the
    *> SR-MAX-NEW new tokens stays within the window.
    IF CONTEXT-LEN < SR-PROMPT-KEEP
        MOVE CONTEXT-LEN TO FWD-N-TOKENS
    ELSE
        MOVE SR-PROMPT-KEEP TO FWD-N-TOKENS
    END-IF
    COMPUTE SR-J = CONTEXT-LEN - FWD-N-TOKENS
    PERFORM VARYING SR-I FROM 1 BY 1 UNTIL SR-I > FWD-N-TOKENS
        MOVE CONTEXT-TOKENS(SR-J + SR-I) TO FWD-TOKENS(SR-I)
    END-PERFORM

    DISPLAY " "
    MOVE 'Y' TO TOK-DEC-AT-START
    MOVE 0 TO SMP-COL
    PERFORM SMP-GENERATE
    DISPLAY " "
    PERFORM SMP-SHOW-TIMING
    ADD SMP-ELAPSED-HS TO SR-TOTAL-HS
    ADD SMP-GEN-COUNT TO SR-TOTAL-TOK
    ADD SMP-UNK-COUNT TO SR-TOTAL-UNK
    PERFORM VARYING SR-I FROM 1 BY 1 UNTIL SR-I > SMP-GEN-COUNT
        MOVE SMP-GEN-IDS(SR-I) TO SR-TOKEN-IN
        PERFORM SR-CONTEXT-APPEND
    END-PERFORM

    MOVE CHOICE-TARGET(SR-CUR, SR-C) TO SR-KEY
    PERFORM SR-FIND-NODE
    MOVE SR-FOUND TO SR-CUR
    .

*> At an ending: R restarts, Q (or end of input) quits.
SR-ASK-RESTART.
    MOVE 'N' TO SR-VALID
    PERFORM UNTIL SR-VALID = 'Y'
        DISPLAY " "
        DISPLAY "Play again? (R = restart, Q = quit): " WITH NO ADVANCING
        PERFORM SR-READ-INPUT
        IF SR-EOF = 'Y'
            DISPLAY " "
            DISPLAY "(end of input)"
            MOVE 'Y' TO SR-QUIT
            MOVE 'Y' TO SR-VALID
        ELSE
            MOVE SPACE TO SR-CH
            IF SR-IN-LEN = 1
                MOVE SR-INPUT(SR-IN-FIRST:1) TO SR-CH
            END-IF
            EVALUATE SR-CH
                WHEN "R"
                WHEN "r"
                    MOVE 'Y' TO SR-GAME-OVER
                    MOVE 'Y' TO SR-VALID
                    DISPLAY " "
                    DISPLAY "--- The story begins again ---"
                WHEN "Q"
                WHEN "q"
                    MOVE 'Y' TO SR-QUIT
                    MOVE 'Y' TO SR-VALID
                WHEN OTHER
                    DISPLAY "Please enter R to restart or Q to quit."
            END-EVALUATE
        END-IF
    END-PERFORM
    .

*> Read one input line into SR-INPUT; SR-IN-FIRST / SR-IN-LEN delimit the
*> text without surrounding blanks (SR-IN-LEN 0 if blank); SR-EOF = 'Y' at
*> end of input.
SR-READ-INPUT.
    MOVE SPACES TO SR-INPUT
    IF SR-IN-OPEN = 'Y'
        READ SR-IN-FILE
            AT END MOVE 'Y' TO SR-EOF
            NOT AT END MOVE SR-IN-REC TO SR-INPUT
        END-READ
    ELSE
        ACCEPT SR-INPUT
    END-IF
    INSPECT SR-INPUT REPLACING ALL X"00" BY SPACE
                               ALL X"09" BY SPACE
                               ALL X"0D" BY SPACE
    MOVE 0 TO SR-IN-FIRST SR-IN-LEN
    PERFORM VARYING SR-I FROM 1 BY 1 UNTIL SR-I > 256
        IF SR-INPUT(SR-I:1) NOT = SPACE
            IF SR-IN-FIRST = 0
                MOVE SR-I TO SR-IN-FIRST
            END-IF
            COMPUTE SR-IN-LEN = SR-I - SR-IN-FIRST + 1
        END-IF
    END-PERFORM
    IF SR-IN-OPEN NOT = 'Y'
        IF SR-IN-LEN = 0
            ADD 1 TO SR-EMPTY-RUN
            IF SR-EMPTY-RUN >= 5
                MOVE 'Y' TO SR-EOF
            END-IF
        ELSE
            MOVE 0 TO SR-EMPTY-RUN
        END-IF
    END-IF
    .

*> ---------------------------------------------------------------------
*> Context: encode SR-WTEXT(1:SR-WTEXT-LEN) and append its tokens.
SR-CONTEXT-ADD-TEXT.
    IF SR-WTEXT-LEN = 0
        EXIT PARAGRAPH
    END-IF
    MOVE SPACES TO TOK-TEXT
    MOVE SR-WTEXT TO TOK-TEXT
    MOVE SR-WTEXT-LEN TO TOK-TEXT-LEN
    PERFORM TOK-ENCODE
    PERFORM VARYING SR-I FROM 1 BY 1 UNTIL SR-I > TOK-ID-COUNT
        MOVE TOK-IDS(SR-I) TO SR-TOKEN-IN
        PERFORM SR-CONTEXT-APPEND
    END-PERFORM
    .

*> Append SR-TOKEN-IN, keeping only the last SR-WIN tokens (Req 8.5).
SR-CONTEXT-APPEND.
    IF CONTEXT-LEN >= SR-WIN
        PERFORM VARYING SR-J FROM 2 BY 1 UNTIL SR-J > CONTEXT-LEN
            MOVE CONTEXT-TOKENS(SR-J) TO CONTEXT-TOKENS(SR-J - 1)
        END-PERFORM
        SUBTRACT 1 FROM CONTEXT-LEN
    END-IF
    ADD 1 TO CONTEXT-LEN
    MOVE SR-TOKEN-IN TO CONTEXT-TOKENS(CONTEXT-LEN)
    .

*> ---------------------------------------------------------------------
*> Word wrap (see SR-WTEXT). Words are split only if longer than a line.
SR-WRAP-PRINT.
    IF SR-WTEXT-LEN = 0
        EXIT PARAGRAPH
    END-IF
    MOVE SPACES TO SR-LBUF
    MOVE 0 TO SR-LLEN
    IF SR-PFX1-LEN > 0
        MOVE SR-PFX1(1:SR-PFX1-LEN) TO SR-LBUF(1:SR-PFX1-LEN)
        MOVE SR-PFX1-LEN TO SR-LLEN
    END-IF
    MOVE 'N' TO SR-LHAS
    MOVE 1 TO SR-WP
    PERFORM UNTIL SR-WP > SR-WTEXT-LEN
        IF SR-WTEXT(SR-WP:1) = SPACE
            ADD 1 TO SR-WP
        ELSE
            MOVE SR-WP TO SR-WS
            PERFORM UNTIL SR-WP > SR-WTEXT-LEN
                IF SR-WTEXT(SR-WP:1) = SPACE
                    EXIT PERFORM
                END-IF
                ADD 1 TO SR-WP
            END-PERFORM
            COMPUTE SR-WL = SR-WP - SR-WS
            PERFORM SR-WRAP-WORD
        END-IF
    END-PERFORM
    IF SR-LHAS = 'Y'
        PERFORM SR-WRAP-FLUSH
    END-IF
    .

*> Place the word SR-WTEXT(SR-WS:SR-WL) on the current line.
SR-WRAP-WORD.
    IF SR-LHAS = 'Y'
        IF SR-LLEN + 1 + SR-WL > SR-WIDTH
            PERFORM SR-WRAP-FLUSH
        ELSE
            ADD 1 TO SR-LLEN
        END-IF
    END-IF
    PERFORM UNTIL SR-WL = 0
        COMPUTE SR-AVAIL = SR-WIDTH - SR-LLEN
        IF SR-AVAIL = 0
            PERFORM SR-WRAP-FLUSH
        ELSE
            IF SR-WL < SR-AVAIL
                MOVE SR-WL TO SR-TAKE
            ELSE
                MOVE SR-AVAIL TO SR-TAKE
            END-IF
            MOVE SR-WTEXT(SR-WS:SR-TAKE) TO SR-LBUF(SR-LLEN + 1:SR-TAKE)
            ADD SR-TAKE TO SR-LLEN
            ADD SR-TAKE TO SR-WS
            SUBTRACT SR-TAKE FROM SR-WL
            MOVE 'Y' TO SR-LHAS
        END-IF
    END-PERFORM
    .

*> Print the current line and start a continuation line.
SR-WRAP-FLUSH.
    DISPLAY SR-LBUF(1:SR-LLEN)
    MOVE SPACES TO SR-LBUF
    MOVE 0 TO SR-LLEN
    IF SR-PFX2-LEN > 0
        MOVE SR-PFX2(1:SR-PFX2-LEN) TO SR-LBUF(1:SR-PFX2-LEN)
        MOVE SR-PFX2-LEN TO SR-LLEN
    END-IF
    MOVE 'N' TO SR-LHAS
    .

*> SR-WTEXT-LEN = length of SR-WTEXT(1:SR-SCAN-MAX) without trailing blanks.
SR-CALC-WLEN.
    MOVE SR-SCAN-MAX TO SR-WTEXT-LEN
    PERFORM UNTIL SR-WTEXT-LEN = 0
        IF SR-WTEXT(SR-WTEXT-LEN:1) NOT = SPACE
            EXIT PERFORM
        END-IF
        SUBTRACT 1 FROM SR-WTEXT-LEN
    END-PERFORM
    .

*> ---------------------------------------------------------------------
*> Story file loading.
SR-LOAD-STORY.
    OPEN INPUT SR-STORY-FILE
    IF SR-STORY-STATUS NOT = "00"
        DISPLAY "STORY ERROR: cannot open story file "
                FUNCTION TRIM(SR-STORY-PATH)
                " (status " SR-STORY-STATUS ")"
        PERFORM SR-FAIL
    END-IF
    MOVE 'N' TO SR-STORY-EOF
    PERFORM UNTIL SR-STORY-EOF = 'Y'
        READ SR-STORY-FILE
            AT END MOVE 'Y' TO SR-STORY-EOF
            NOT AT END PERFORM SR-PARSE-LINE
        END-READ
    END-PERFORM
    CLOSE SR-STORY-FILE
    IF SR-START-SEEN NOT = 'Y'
        DISPLAY "STORY ERROR: " FUNCTION TRIM(SR-STORY-PATH)
                " has no START line"
        PERFORM SR-FAIL
    END-IF
    IF SR-NODE-COUNT = 0
        DISPLAY "STORY ERROR: " FUNCTION TRIM(SR-STORY-PATH)
                " defines no NODE"
        PERFORM SR-FAIL
    END-IF
    .

SR-PARSE-LINE.
    ADD 1 TO SR-LINE-NO
    MOVE SR-STORY-REC TO SR-LINE
    INSPECT SR-LINE REPLACING ALL X"00" BY SPACE
                              ALL X"09" BY SPACE
                              ALL X"0D" BY SPACE
    MOVE 256 TO SR-LINE-LEN
    PERFORM UNTIL SR-LINE-LEN = 0
        IF SR-LINE(SR-LINE-LEN:1) NOT = SPACE
            EXIT PERFORM
        END-IF
        SUBTRACT 1 FROM SR-LINE-LEN
    END-PERFORM
    IF SR-LINE-LEN = 0
        EXIT PARAGRAPH
    END-IF
    MOVE 1 TO SR-POS
    PERFORM SR-NEXT-WORD
    EVALUATE SR-WORD
        WHEN "START"
            PERFORM SR-NEXT-WORD
            PERFORM SR-CHECK-ID
            IF SR-START-SEEN = 'Y'
                DISPLAY "STORY ERROR: line " FUNCTION TRIM(SR-SHOW-NUM)
                        ": START given twice"
                PERFORM SR-FAIL
            END-IF
            MOVE SR-WORD TO START-NODE
            MOVE 'Y' TO SR-START-SEEN
        WHEN "NODE"
            PERFORM SR-NEXT-WORD
            PERFORM SR-CHECK-ID
            MOVE SR-WORD TO SR-KEY
            PERFORM SR-FIND-NODE
            IF SR-FOUND > 0
                DISPLAY "STORY ERROR: node '" FUNCTION TRIM(SR-KEY)
                        "' is defined twice"
                PERFORM SR-FAIL
            END-IF
            IF SR-NODE-COUNT >= 64
                DISPLAY "STORY ERROR: node '" FUNCTION TRIM(SR-KEY)
                        "' exceeds the limit of 64 nodes"
                PERFORM SR-FAIL
            END-IF
            ADD 1 TO SR-NODE-COUNT
            MOVE SR-NODE-COUNT TO SR-N
            MOVE SR-KEY TO NODE-ID(SR-N)
            MOVE SPACES TO NODE-TEXT(SR-N)
            MOVE 'N' TO IS-ENDING(SR-N)
            MOVE 0 TO NUM-CHOICES(SR-N)
            MOVE 0 TO NODE-TLEN(SR-N)
        WHEN "END"
            PERFORM SR-NEED-NODE
            IF NUM-CHOICES(SR-N) > 0
                DISPLAY "STORY ERROR: node '" FUNCTION TRIM(NODE-ID(SR-N))
                        "' is marked END but has choices"
                PERFORM SR-FAIL
            END-IF
            MOVE 'Y' TO IS-ENDING(SR-N)
        WHEN "TEXT"
            PERFORM SR-NEED-NODE
            PERFORM SR-REST-OF-LINE
            IF SR-REST-LEN > 0
                PERFORM SR-APPEND-NODE-TEXT
            END-IF
        WHEN "CHOICE"
            PERFORM SR-NEED-NODE
            PERFORM SR-PARSE-CHOICE
        WHEN OTHER
            DISPLAY "STORY ERROR: line " FUNCTION TRIM(SR-SHOW-NUM)
                    ": unknown directive '"
                    SR-LINE(1:SR-WORD-LEN) "'"
            PERFORM SR-FAIL
    END-EVALUATE
    .

*> CHOICE <n> <target> <text> for node SR-N.
SR-PARSE-CHOICE.
    IF IS-ENDING(SR-N) = 'Y'
        DISPLAY "STORY ERROR: node '" FUNCTION TRIM(NODE-ID(SR-N))
                "' is an ending node but has a CHOICE"
        PERFORM SR-FAIL
    END-IF
    IF NUM-CHOICES(SR-N) < 9
        ADD 1 TO NUM-CHOICES(SR-N)
    END-IF
    MOVE NUM-CHOICES(SR-N) TO SR-C
    PERFORM SR-NEXT-WORD
    MOVE 0 TO SR-ORD
    IF SR-WORD-LEN = 1
        MOVE SR-WORD(1:1) TO SR-CH
        COMPUTE SR-ORD = FUNCTION ORD(SR-CH)
    END-IF
    IF SR-ORD NOT = 49 + SR-C
        MOVE SR-C TO SR-SHOW-NUM2
        DISPLAY "STORY ERROR: node '" FUNCTION TRIM(NODE-ID(SR-N))
                "': CHOICE number should be " FUNCTION TRIM(SR-SHOW-NUM2)
        PERFORM SR-FAIL
    END-IF
    PERFORM SR-NEXT-WORD
    IF SR-WORD-LEN = 0 OR SR-WORD-LEN > 16
        DISPLAY "STORY ERROR: node '" FUNCTION TRIM(NODE-ID(SR-N))
                "': CHOICE needs a target id of 1-16 characters"
        PERFORM SR-FAIL
    END-IF
    PERFORM SR-REST-OF-LINE
    IF SR-REST-LEN = 0
        DISPLAY "STORY ERROR: node '" FUNCTION TRIM(NODE-ID(SR-N))
                "': CHOICE has no text"
        PERFORM SR-FAIL
    END-IF
    *> More than 3 choices are only counted; validation reports them.
    IF SR-C <= 3
        MOVE SR-WORD TO CHOICE-TARGET(SR-N, SR-C)
        MOVE SPACES TO CHOICE-TEXT(SR-N, SR-C)
        MOVE SR-LINE(SR-POS:SR-REST-LEN) TO CHOICE-TEXT(SR-N, SR-C)
    END-IF
    .

*> Append SR-LINE(SR-POS:SR-REST-LEN) to NODE-TEXT(SR-N), space-separated.
*> (gcobol rejects a subscript followed by reference modification, so the
*> text is edited in SR-TBUF.)
SR-APPEND-NODE-TEXT.
    MOVE NODE-TLEN(SR-N) TO SR-I
    IF SR-I > 0
        ADD 1 TO SR-I
    END-IF
    IF SR-I + SR-REST-LEN > 2048
        DISPLAY "STORY ERROR: node '" FUNCTION TRIM(NODE-ID(SR-N))
                "' text is longer than 2048 characters"
        PERFORM SR-FAIL
    END-IF
    MOVE NODE-TEXT(SR-N) TO SR-TBUF
    MOVE SR-LINE(SR-POS:SR-REST-LEN) TO SR-TBUF(SR-I + 1:SR-REST-LEN)
    MOVE SR-TBUF TO NODE-TEXT(SR-N)
    COMPUTE NODE-TLEN(SR-N) = SR-I + SR-REST-LEN
    .

*> SR-WORD(1:SR-WORD-LEN) = next blank-delimited word of SR-LINE at SR-POS.
SR-NEXT-WORD.
    PERFORM UNTIL SR-POS > SR-LINE-LEN
        IF SR-LINE(SR-POS:1) NOT = SPACE
            EXIT PERFORM
        END-IF
        ADD 1 TO SR-POS
    END-PERFORM
    MOVE SR-POS TO SR-WSTART
    PERFORM UNTIL SR-POS > SR-LINE-LEN
        IF SR-LINE(SR-POS:1) = SPACE
            EXIT PERFORM
        END-IF
        ADD 1 TO SR-POS
    END-PERFORM
    COMPUTE SR-WORD-LEN = SR-POS - SR-WSTART
    MOVE SPACES TO SR-WORD
    IF SR-WORD-LEN > 0
        MOVE SR-LINE(SR-WSTART:SR-WORD-LEN) TO SR-WORD
    END-IF
    MOVE SR-LINE-NO TO SR-SHOW-NUM
    .

*> Skip blanks; SR-LINE(SR-POS:SR-REST-LEN) is the rest of the line.
SR-REST-OF-LINE.
    PERFORM UNTIL SR-POS > SR-LINE-LEN
        IF SR-LINE(SR-POS:1) NOT = SPACE
            EXIT PERFORM
        END-IF
        ADD 1 TO SR-POS
    END-PERFORM
    IF SR-POS > SR-LINE-LEN
        MOVE 0 TO SR-REST-LEN
    ELSE
        COMPUTE SR-REST-LEN = SR-LINE-LEN - SR-POS + 1
    END-IF
    .

SR-CHECK-ID.
    IF SR-WORD-LEN = 0 OR SR-WORD-LEN > 16
        DISPLAY "STORY ERROR: line " FUNCTION TRIM(SR-SHOW-NUM)
                ": expected a node id of 1-16 characters"
        PERFORM SR-FAIL
    END-IF
    .

*> TEXT / END / CHOICE must follow a NODE line; SR-N = current node.
SR-NEED-NODE.
    IF SR-NODE-COUNT = 0
        DISPLAY "STORY ERROR: line " FUNCTION TRIM(SR-SHOW-NUM) ": "
                SR-LINE(1:SR-WORD-LEN) " before any NODE"
        PERFORM SR-FAIL
    END-IF
    MOVE SR-NODE-COUNT TO SR-N
    .

*> SR-FOUND = index of the node whose id is SR-KEY, 0 if none.
SR-FIND-NODE.
    MOVE 0 TO SR-FOUND
    PERFORM VARYING SR-J FROM 1 BY 1 UNTIL SR-J > SR-NODE-COUNT
        IF NODE-ID(SR-J) = SR-KEY
            MOVE SR-J TO SR-FOUND
            EXIT PERFORM
        END-IF
    END-PERFORM
    .

*> Req 8.2: START and CHOICE targets defined; 2-3 choices per non-ending.
SR-VALIDATE-STORY.
    MOVE START-NODE TO SR-KEY
    PERFORM SR-FIND-NODE
    IF SR-FOUND = 0
        DISPLAY "STORY ERROR: START node '" FUNCTION TRIM(START-NODE)
                "' is not defined"
        PERFORM SR-FAIL
    END-IF
    MOVE SR-FOUND TO SR-START-IDX
    PERFORM VARYING SR-N FROM 1 BY 1 UNTIL SR-N > SR-NODE-COUNT
        IF IS-ENDING(SR-N) NOT = 'Y'
            IF NUM-CHOICES(SR-N) < 2 OR NUM-CHOICES(SR-N) > 3
                MOVE NUM-CHOICES(SR-N) TO SR-SHOW-NUM
                DISPLAY "STORY ERROR: node '" FUNCTION TRIM(NODE-ID(SR-N))
                        "' has " FUNCTION TRIM(SR-SHOW-NUM)
                        " choice(s); a non-ending node needs 2 or 3"
                PERFORM SR-FAIL
            END-IF
            PERFORM VARYING SR-C FROM 1 BY 1 UNTIL SR-C > NUM-CHOICES(SR-N)
                MOVE CHOICE-TARGET(SR-N, SR-C) TO SR-KEY
                PERFORM SR-FIND-NODE
                IF SR-FOUND = 0
                    MOVE SR-C TO SR-SHOW-NUM
                    DISPLAY "STORY ERROR: node '"
                            FUNCTION TRIM(NODE-ID(SR-N)) "' choice "
                            FUNCTION TRIM(SR-SHOW-NUM)
                            " points to undefined node '"
                            FUNCTION TRIM(SR-KEY) "'"
                    PERFORM SR-FAIL
                END-IF
            END-PERFORM
        END-IF
    END-PERFORM
    MOVE SR-NODE-COUNT TO SR-SHOW-NUM
    DISPLAY "Story: " FUNCTION TRIM(SR-SHOW-NUM) " nodes from "
            FUNCTION TRIM(SR-STORY-PATH)
    .

SR-FAIL.
    MOVE 1 TO RETURN-CODE
    STOP RUN
    .

COPY "loader-pd.cpy".
COPY "tokenizer-pd.cpy".
COPY "mathops-pd.cpy".
COPY "forward-pd.cpy".
COPY "sampler-pd.cpy".
