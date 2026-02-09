
;Point d'entrée et Menu

option casemap:none

includelib kernel32.lib
includelib ucrt.lib
includelib legacy_stdio_definitions.lib

; Structures et Constantes
FILETIME STRUCT
    dwLowDateTime  DWORD ?
    dwHighDateTime DWORD ?
FILETIME ENDS

WIN32_FIND_DATAA STRUCT
    dwFileAttributes     DWORD ?
    ftCreationTime       FILETIME <>
    ftLastAccessTime     FILETIME <>
    ftLastWriteTime      FILETIME <>
    nFileSizeHigh        DWORD ?
    nFileSizeLow         DWORD ?
    dwReserved0          DWORD ?
    dwReserved1          DWORD ?
    cFileName            BYTE 260 DUP(?)
    cAlternateFileName   BYTE 14 DUP(?)
WIN32_FIND_DATAA ENDS

MAX_FILES       EQU 32
MAX_NAME_LEN    EQU 260
INVALID_HANDLE_VALUE EQU -1

; 
EXTERN printf:PROC
EXTERN scanf:PROC
EXTERN FindFirstFileA:PROC
EXTERN FindNextFileA:PROC
EXTERN FindClose:PROC

; Venant de Programs.asm
EXTERN fileCount:DWORD
EXTERN fileNames:BYTE
EXTERN launchProgram:PROC
EXTERN closeProgram:PROC
EXTERN useProgram:PROC
EXTERN displayMemoryInfo:PROC
EXTERN handleMemoryAccess:PROC

; Venant de Memory.asm
EXTERN initMemory:PROC

.data
; Recherche Fichiers
maskTxt     db "programs\\*.txt",0
findData    WIN32_FIND_DATAA <>
hFind       dq 0

; Messages Main
msgNoFile           db "Aucun fichier .txt dans le dossier 'programs'.",10,0
msgList             db "Fichiers disponibles dans 'programs':",10,0
msgEntryWithStatus  db "%d - %s [%s]",10,0
msgCountFmt         db "--",10,10,0
statusClosedInit    db "ferme",0

; Menu
msgMenuTitle    db 10,"====== MENU PRINCIPAL ======",10,0
msgMenu1        db "1 - Lancer un programme",10,0
msgMenu2        db "2 - Afficher l'etat de la memoire",10,0
msgMenu3        db "3 - Fermer un programme",10,0
msgMenu4        db "4 - Selectionner un programme actif",10,0
msgMenu5        db "5 - Demande d'acces memoire pour le programme actif",10,0
msgMenu0        db "0 - Quitter",10,10,0
msgMenuChoice   db "Votre choix : ",0
msgInvalidChoice db "Choix de menu invalide.",10,0
msgChoiceLaunch db "Entrez le numero du programme : ",0
msgInvalidIndex db "Numero invalide.",10,0

fmtInt          db "%d",0
choice          dd 0
selectedIndex   dd 0

.code


main PROC
    sub rsp, 40

    call initMemory

    ;Lister fichiers 
    mov rcx, OFFSET maskTxt
    lea rdx, findData
    call FindFirstFileA
    mov [hFind], rax
    cmp rax, INVALID_HANDLE_VALUE
    je NO_FILES

    mov rcx, OFFSET msgList
    call printf
    mov dword ptr [fileCount], 0

ENUM_LOOP:
    mov eax, dword ptr [fileCount]
    cmp eax, MAX_FILES
    jge END_ENUM

    ; Copie Nom -> fileNames[i]
    mov eax, dword ptr [fileCount]
    imul eax, MAX_NAME_LEN
    lea rdi, fileNames[rax]
    lea rsi, findData.cFileName
    mov edx, MAX_NAME_LEN
CP_LOOP:
    cmp edx, 0
    je CP_DONE
    mov al, [rsi]
    mov [rdi], al
    inc rsi
    inc rdi
    dec edx
    cmp al, 0
    jne CP_LOOP
CP_DONE:

    ; Affichage initial
    mov eax, dword ptr [fileCount]
    inc eax
    mov edx, eax
    mov eax, dword ptr [fileCount]
    imul eax, MAX_NAME_LEN
    lea r8, fileNames[rax]
    lea r9, statusClosedInit
    mov rcx, OFFSET msgEntryWithStatus
    call printf

    inc dword ptr [fileCount]

    mov rcx, qword ptr [hFind]
    lea rdx, findData
    call FindNextFileA
    test eax, eax
    jne ENUM_LOOP

END_ENUM:
    mov rcx, qword ptr [hFind]
    call FindClose

    mov ecx, dword ptr [fileCount]
    cmp ecx, 0
    je NO_FILES

    mov rcx, OFFSET msgCountFmt
    mov edx, ecx
    call printf

; Boucle Menu
MENU_LOOP:
    mov rcx, OFFSET msgMenuTitle
    call printf
    mov rcx, OFFSET msgMenu1
    call printf
    mov rcx, OFFSET msgMenu2
    call printf
    mov rcx, OFFSET msgMenu3
    call printf
    mov rcx, OFFSET msgMenu4
    call printf
    mov rcx, OFFSET msgMenu5
    call printf
    mov rcx, OFFSET msgMenu0
    call printf
    mov rcx, OFFSET msgMenuChoice
    call printf

    mov rcx, OFFSET fmtInt
    lea rdx, choice
    call scanf

    mov eax, [choice]
    cmp eax, 0
    je EXIT
    cmp eax, 1
    je CASE_1
    cmp eax, 2
    je CASE_2
    cmp eax, 3
    je CASE_3
    cmp eax, 4
    je CASE_4
    cmp eax, 5
    je CASE_5

    mov rcx, OFFSET msgInvalidChoice
    call printf
    jmp MENU_LOOP

CASE_1: ; Launch
    call SELECT_PROG
    cmp eax, -1
    je MENU_LOOP
    mov ecx, eax
    call launchProgram
    jmp MENU_LOOP

CASE_2: ; Display
    call displayMemoryInfo
    jmp MENU_LOOP

CASE_3: ; Close
    call SELECT_PROG
    cmp eax, -1
    je MENU_LOOP
    mov ecx, eax
    call closeProgram
    jmp MENU_LOOP

CASE_4: ; Use
    call SELECT_PROG
    cmp eax, -1
    je MENU_LOOP
    mov ecx, eax
    call useProgram
    jmp MENU_LOOP

CASE_5: ; Access
    call handleMemoryAccess
    jmp MENU_LOOP

NO_FILES:
    mov rcx, OFFSET msgNoFile
    call printf
    jmp EXIT

EXIT:
    xor eax, eax
    add rsp, 40
    ret

; 
SELECT_PROG:
    sub rsp, 40
    mov rcx, OFFSET msgChoiceLaunch
    call printf
    mov rcx, OFFSET fmtInt
    lea rdx, choice
    call scanf
    
    mov eax, [choice]
    dec eax ; 0-based
    cmp eax, 0
    jl SP_BAD
    mov edx, [fileCount]
    cmp eax, edx
    jge SP_BAD
    
    add rsp, 40
    ret

SP_BAD:
    mov rcx, OFFSET msgInvalidIndex
    call printf
    mov eax, -1
    add rsp, 40
    ret

main ENDP

END