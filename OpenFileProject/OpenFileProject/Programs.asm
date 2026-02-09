
; Programs.asm : Gestionnaire de programmes et Affichage

option casemap:none

includelib kernel32.lib
includelib ucrt.lib
includelib legacy_stdio_definitions.lib

; Constantes
MAX_FILES       EQU 32
MAX_NAME_LEN    EQU 260
BUFFER_SIZE     EQU 512

STATUS_CLOSED   EQU 0
STATUS_OPEN     EQU 1
STATUS_RUNNING  EQU 2
STATUS_SWAPPED  EQU 3

; 
EXTERN printf:PROC
EXTERN scanf:PROC
EXTERN fopen:PROC
EXTERN fgets:PROC
EXTERN fclose:PROC
EXTERN atoi:PROC

; Venant de Memory.asm
EXTERN ramBase:QWORD
EXTERN vmBase:QWORD
EXTERN ramUsed:QWORD
EXTERN vmUsed:QWORD
EXTERN RAM_SIZE:QWORD
EXTERN VM_SIZE:QWORD
EXTERN swapOutOneProgram:PROC
EXTERN reloadFromVM:PROC

; --- Publics ---
PUBLIC fileCount, fileNames, progSizes, progRamAddr, progVmAddr, progStatus, progUsed
PUBLIC activeProgIndex, currentProgIndex
PUBLIC launchProgram, closeProgram, useProgram, handleMemoryAccess, displayMemoryInfo

.data
; 
fileCount       dd 0
fileNames       db MAX_FILES * MAX_NAME_LEN DUP(0)

progSizes       dq MAX_FILES DUP(0)
progRamAddr     dq MAX_FILES DUP(0)
progVmAddr      dq MAX_FILES DUP(0)
progStatus      dd MAX_FILES DUP(0)
progUsed        dq MAX_FILES DUP(0)

currentProgIndex dd 0
activeProgIndex  dd -1

; Buffers locaux
baseDir         db "programs\\",0
fullPath        db 300 DUP(0)
lineBuffer      db BUFFER_SIZE DUP(0)
filePtr         dq 0

; Formats
modeRead        db "r",0
lineFmt         db "%s",0
fmtAddr         db "%llu",0
memQuery        dq 0

; Messages
msgNowRunning       db 10,"Programme '%s' charge en RAM et en cours d'execution.",10,10,0
msgSwapTry          db "RAM insuffisante, tentative de swapping...",10,0
msgSwapFail         db "Swapping impossible : aucun programme deplacable ou memoire virtuelle pleine.",10,0
msgOpenError        db "Impossible d'ouvrir le fichier.",10,0
msgOpenErrorFmt     db "Erreur de lecture du fichier.",10,0

msgAlreadyClosed    db "Programme deja ferme.",10,0
msgClosedOK         db "Programme ferme et memoire liberee.",10,0

msgProgNotLoaded    db "Programme non charge (ferme).",10,0
msgProgInVM         db "Programme actif en memoire virtuelle, tentative de chargement en RAM...",10,0
msgUseNoRam         db "Impossible de ramener le programme en RAM (meme avec swapping).",10,0
msgSetActiveOK      db "Programme defini comme programme actif.",10,0
msgUseHeader        db 10,"Instructions du programme actif :",10,0

msgNoActiveProg     db "Aucun programme actif.",10,0
msgAskAddr          db "Adresse memoire a tester (en entier, ex: 140737488355328) : ",0
msgAccOK            db "Acces MEM autorise pour ce programme.",10,0
msgAccNO            db "Acces MEM REFUSE pour ce programme.",10,0

msgMemHeader        db 10,"=== Etat de la memoire ===",10,0
fmtRamRange         db "RAM : [%p - %p]",10,0
fmtVmRange          db "VM  : [%p - %p]",10,10,0
fmtProgInfo1        db "%d - %s | Etat: %s",10,0
fmtProgInfo2        db "    RAM: [%p - %p]",10,0
fmtProgInfo3        db "    VM : [%p - %p]",10,10,0

statusClosed    db "ferme",0
statusOpen      db "ouvert",0
statusRunning   db "en cours d'execution",0
statusSwapped   db "swappe",0

.code


; lancer un programme
; RCX = index

launchProgram PROC
    sub rsp, 40
    mov dword ptr [currentProgIndex], ecx

    ; Construire chemin
    lea rdi, fullPath
    lea rsi, baseDir
LP_COPY_BASE:
    mov al, [rsi]
    mov [rdi], al
    inc rsi
    inc rdi
    cmp al, 0
    jne LP_COPY_BASE
    dec rdi

    mov eax, dword ptr [currentProgIndex]
    imul eax, MAX_NAME_LEN
    lea rsi, fileNames[rax]
LP_COPY_FILENAME:
    mov al, [rsi]
    mov [rdi], al
    inc rsi
    inc rdi
    cmp al, 0
    jne LP_COPY_FILENAME

    ; Ouvrir Fichier
    lea rcx, fullPath
    mov rdx, OFFSET modeRead
    call fopen
    mov [filePtr], rax
    cmp rax, 0
    je LP_OPEN_ERROR

    ; Lire Taille
    lea rcx, lineBuffer
    mov edx, BUFFER_SIZE
    mov r8, qword ptr [filePtr]
    call fgets
    cmp rax, 0
    je LP_READ_ERROR

    lea rcx, lineBuffer
    call atoi
    movsxd rdx, eax              ; rdx = taille

    ; Stocker taille
    mov eax, dword ptr [currentProgIndex]
    imul eax, 8
    mov [progSizes + rax], rdx

TRY_ALLOC:
    mov eax, dword ptr [currentProgIndex]
    imul eax, 8
    mov rdx, qword ptr [progSizes + rax]

    mov rax, [ramUsed]
    mov r8, [RAM_SIZE]
    mov r9, rax
    add rax, rdx
    cmp rax, r8
    jg LP_NO_RAM

    ; Alloc OK
    mov [ramUsed], rax
    mov r10, [ramBase]
    add r10, r9
    
    mov eax, dword ptr [currentProgIndex]
    imul eax, 8
    mov [progRamAddr + rax], r10

    mov eax, dword ptr [currentProgIndex]
    imul eax, 4
    mov dword ptr [progStatus + rax], STATUS_RUNNING

    mov eax, dword ptr [currentProgIndex]
    imul eax, 8
    mov qword ptr [progUsed + rax], 0

    ; Affichage Succès
    mov eax, dword ptr [currentProgIndex]
    imul eax, MAX_NAME_LEN
    lea rdx, fileNames[rax]
    mov rcx, OFFSET msgNowRunning
    call printf

    ; Lecture reste fichier
LP_READ_INSTR:
    lea rcx, lineBuffer
    mov edx, BUFFER_SIZE
    mov r8, qword ptr [filePtr]
    call fgets
    cmp rax, 0
    je LP_DONE

    ; Simulation copie en RAM 
    mov eax, dword ptr [currentProgIndex]
    imul eax, 8
    mov r9, qword ptr [progUsed + rax]

    
    ; Affichage Ligne
    mov rcx, OFFSET lineFmt
    lea rdx, lineBuffer
    call printf
    jmp LP_READ_INSTR

LP_DONE:
    mov rcx, qword ptr [filePtr]
    call fclose
    jmp LP_EXIT

LP_NO_RAM:
    mov rcx, OFFSET msgSwapTry
    call printf
    call swapOutOneProgram
    cmp eax, 0
    je LP_SWAP_FAIL
    jmp TRY_ALLOC

LP_SWAP_FAIL:
    mov rcx, OFFSET msgSwapFail
    call printf
    mov rcx, qword ptr [filePtr]
    cmp rcx, 0
    je LP_EXIT
    call fclose
    jmp LP_EXIT

LP_OPEN_ERROR:
    mov rcx, OFFSET msgOpenError
    call printf
    jmp LP_EXIT
LP_READ_ERROR:
    mov rcx, OFFSET msgOpenErrorFmt
    call printf
LP_EXIT:
    add rsp, 40
    ret
launchProgram ENDP


; Affichage informations memoires

displayMemoryInfo PROC
    push rbx
    sub rsp, 32

    mov rcx, OFFSET msgMemHeader
    call printf

    ; RAM
    mov rax, qword ptr [ramBase]
    mov rdx, rax
    mov r8,  qword ptr [RAM_SIZE]
    add r8,  rax
    dec r8
    mov rcx, OFFSET fmtRamRange
    call printf

    ; VM
    mov rax, qword ptr [vmBase]
    mov rdx, rax
    mov r8,  qword ptr [VM_SIZE]
    add r8,  rax
    dec r8
    mov rcx, OFFSET fmtVmRange
    call printf

    xor ebx, ebx ; Compteur

DM_LOOP:
    mov eax, dword ptr [fileCount]
    cmp ebx, eax
    jge DM_DONE

    ; Afficher Nom + Statut
    mov eax, ebx
    imul eax, MAX_NAME_LEN
    lea r8, fileNames[rax]

    mov eax, ebx
    imul eax, 4
    mov edx, dword ptr [progStatus + rax]

    cmp edx, STATUS_RUNNING
    je DM_ST_RUNNING
    cmp edx, STATUS_SWAPPED
    je DM_ST_SWAPPED
    cmp edx, STATUS_OPEN
    je DM_ST_OPEN
    lea r9, statusClosed
    jmp DM_ST_PRINT

DM_ST_RUNNING:
    lea r9, statusRunning
    jmp DM_ST_PRINT
DM_ST_SWAPPED:
    lea r9, statusSwapped
    jmp DM_ST_PRINT
DM_ST_OPEN:
    lea r9, statusOpen

DM_ST_PRINT:
    mov eax, ebx
    inc eax
    mov edx, eax
    mov rcx, OFFSET fmtProgInfo1
    call printf

    ; Afficher RAM range
    mov eax, ebx
    imul eax, 8
    lea rax, progRamAddr
    movsxd r10, ebx
    imul r10, 8
    mov rdx, qword ptr [progRamAddr + r10] ; base
    mov r8,  qword ptr [progSizes + r10]   ; size

    cmp rdx, 0
    je DM_RAM_NONE
    mov r11, rdx
    add r11, r8
    dec r11
    mov r8, r11
    jmp DM_RAM_PRINT
DM_RAM_NONE:
    xor rdx, rdx
    xor r8, r8
DM_RAM_PRINT:
    mov rcx, OFFSET fmtProgInfo2
    call printf

    ; Afficher VM range
    movsxd r10, ebx
    imul r10, 8
    mov rdx, qword ptr [progVmAddr + r10]
    mov r8,  qword ptr [progSizes + r10]
    cmp rdx, 0
    je DM_VM_NONE
    mov r11, rdx
    add r11, r8
    dec r11
    mov r8, r11
    jmp DM_VM_PRINT
DM_VM_NONE:
    xor rdx, rdx
    xor r8, r8
DM_VM_PRINT:
    mov rcx, OFFSET fmtProgInfo3
    call printf

    inc ebx
    jmp DM_LOOP

DM_DONE:
    add rsp, 32
    pop rbx
    ret
displayMemoryInfo ENDP


closeProgram PROC
    sub rsp, 40
    mov ecx, ecx
    mov eax, dword ptr [fileCount]
    cmp ecx, eax
    jae CP_END

    mov eax, ecx
    imul eax, 4
    mov edx, dword ptr [progStatus + rax]
    cmp edx, STATUS_CLOSED
    jne CP_DO
    mov rcx, OFFSET msgAlreadyClosed
    call printf
    jmp CP_END

CP_DO:
    cmp edx, STATUS_RUNNING
    jne CP_CLEAN
    
    
    mov eax, ecx
    imul eax, 8
    mov r8, qword ptr [progRamAddr + rax]
    mov r9, qword ptr [progSizes + rax]
    mov r10, r8
    add r10, r9
    
    mov r11, [ramBase]
    add r11, [ramUsed]
    cmp r10, r11
    jne CP_CLEAN
    
    mov rax, [ramUsed]
    sub rax, r9
    mov [ramUsed], rax

CP_CLEAN:
    mov eax, ecx
    imul eax, 8
    mov qword ptr [progRamAddr + rax], 0
    mov qword ptr [progVmAddr + rax], 0
    mov qword ptr [progSizes + rax], 0
    
    mov eax, ecx
    imul eax, 4
    mov dword ptr [progStatus + rax], STATUS_CLOSED

    mov eax, dword ptr [activeProgIndex]
    cmp eax, ecx
    jne CP_MSG
    mov dword ptr [activeProgIndex], -1

CP_MSG:
    mov rcx, OFFSET msgClosedOK
    call printf

CP_END:
    add rsp, 40
    ret
closeProgram ENDP


useProgram PROC
    push rbx
    sub rsp, 32
    mov ebx, ecx    ; Sauvegarde index

    mov eax, dword ptr [fileCount]
    cmp ebx, eax
    jae UP_END

    mov eax, ebx
    imul eax, 4
    mov edx, dword ptr [progStatus + rax]
    cmp edx, STATUS_CLOSED
    jne UP_CHECK_SWAP
    mov rcx, OFFSET msgProgNotLoaded
    call printf
    jmp UP_END

UP_CHECK_SWAP:
    cmp edx, STATUS_SWAPPED
    jne UP_SET_ACTIVE
    
    mov rcx, OFFSET msgProgInVM
    call printf
    
    mov ecx, ebx
    call reloadFromVM
    cmp eax, 0
    jne UP_SET_ACTIVE
    
    mov rcx, OFFSET msgUseNoRam
    call printf
    jmp UP_END

UP_SET_ACTIVE:
    mov dword ptr [activeProgIndex], ebx
    mov rcx, OFFSET msgSetActiveOK
    call printf

    ; Afficher instructions
    lea rdi, fullPath
    lea rsi, baseDir
UP_CP1:
    mov al, [rsi]
    mov [rdi], al
    inc rsi
    inc rdi
    cmp al, 0
    jne UP_CP1
    dec rdi

    mov eax, ebx
    imul eax, MAX_NAME_LEN
    lea rsi, fileNames[rax]
UP_CP2:
    mov al, [rsi]
    mov [rdi], al
    inc rsi
    inc rdi
    cmp al, 0
    jne UP_CP2

    lea rcx, fullPath
    mov rdx, OFFSET modeRead
    call fopen
    mov [filePtr], rax
    cmp rax, 0
    je UP_DONE

    ; Skip ligne 1
    lea rcx, lineBuffer
    mov edx, BUFFER_SIZE
    mov r8, qword ptr [filePtr]
    call fgets

    mov rcx, OFFSET msgUseHeader
    call printf

UP_READ:
    lea rcx, lineBuffer
    mov edx, BUFFER_SIZE
    mov r8, qword ptr [filePtr]
    call fgets
    cmp rax, 0
    je UP_CLOSE
    
    mov rcx, OFFSET lineFmt
    lea rdx, lineBuffer
    call printf
    jmp UP_READ

UP_CLOSE:
    mov rcx, qword ptr [filePtr]
    call fclose

UP_DONE:
UP_END:
    add rsp, 32
    pop rbx
    ret
useProgram ENDP


handleMemoryAccess PROC
    sub rsp, 40
    mov eax, dword ptr [activeProgIndex]
    cmp eax, -1
    jne HA_START
    mov rcx, OFFSET msgNoActiveProg
    call printf
    jmp HA_END

HA_START:
    mov ecx, eax ; index
    mov rcx, OFFSET msgAskAddr
    call printf
    
    mov rcx, OFFSET fmtAddr
    lea rdx, memQuery
    call scanf
    
    mov rax, qword ptr [memQuery]
    mov ecx, dword ptr [activeProgIndex]

    ; Vérifier si Running
    mov edx, ecx
    imul edx, 4
    mov edx, dword ptr [progStatus + rdx]
    cmp edx, STATUS_RUNNING
    jne HA_NO

    
    mov eax, ecx
    imul eax, 8
    mov r8, qword ptr [progRamAddr + rax] ; debut
    mov r9, qword ptr [progSizes + rax]   ; taille
    
    cmp r8, 0
    je HA_NO
    
    mov rdx, r8
    mov r11, r8
    add r11, r9
    dec r11       ; fin

    mov rax, qword ptr [memQuery]
    cmp rax, rdx
    jb HA_NO
    cmp rax, r11
    ja HA_NO

    mov rcx, OFFSET msgAccOK
    call printf
    jmp HA_END

HA_NO:
    mov rcx, OFFSET msgAccNO
    call printf

HA_END:
    add rsp, 40
    ret
handleMemoryAccess ENDP

END