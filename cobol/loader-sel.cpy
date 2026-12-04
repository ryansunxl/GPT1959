*> loader-sel.cpy : FILE-CONTROL entry for the Weights_File (LDR-).
*> COPY this inside the including program's FILE-CONTROL paragraph.
*> The path comes from LDR-WEIGHTS-PATH (declared in loader-ws.cpy); the
*> caller may MOVE a different path into it before PERFORM LDR-LOAD.
    SELECT LDR-WEIGHTS-FILE ASSIGN TO LDR-WEIGHTS-PATH
        ORGANIZATION IS SEQUENTIAL
        ACCESS MODE IS SEQUENTIAL
        FILE STATUS IS LDR-WEIGHTS-STATUS.
