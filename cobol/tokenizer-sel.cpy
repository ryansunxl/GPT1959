*> tokenizer-sel.cpy : FILE-CONTROL entry for the Vocab_File (TOK-).
*> COPY this inside the including program's FILE-CONTROL paragraph, next to
*> COPY "loader-sel.cpy". The path comes from TOK-VOCAB-PATH (declared in
*> tokenizer-ws.cpy); the caller may MOVE a different path into it before
*> PERFORM TOK-LOAD-VOCAB.
    SELECT TOK-VOCAB-FILE ASSIGN TO TOK-VOCAB-PATH
        ORGANIZATION IS LINE SEQUENTIAL
        FILE STATUS IS TOK-VOCAB-STATUS.
