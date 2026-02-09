
option casemap:none

includelib kernel32.lib
includelib ucrt.lib
includelib legacy_stdio_definitions.lib


MAX_FILES       EQU 32
MAX_NAME_LEN    EQU 260
STATUS_RUNNING  EQU 2
STATUS_SWAPPED  EQU 3


EXTERN printf:PROC
EXTERN VirtualAlloc:PROC



EXTERN fileCount:DWORD
EXTERN fileNames:BYTE
EXTERN progSizes:QWORD
EXTERN progRamAddr:QWORD
EXTERN progVmAddr:QWORD
EXTERN progStatus:DWORD
EXTERN progUsed:QWORD


PUBLIC ramBase, vmBase, ramUsed, vmUsed, RAM_SIZE, VM_SIZE
PUBLIC initMemory, swapOutOneProgram, reloadFromVM

.data
; Configuration Mémoire
RAM_SIZE        dq 2048          ; 2 Ko pour tester le swap facilement 
VM_SIZE         dq 10485760      ; 10 Mo

ramBase         dq 0
vmBase          dq 0
ramUsed         dq 0
vmUsed          dq 0

; Messages
msgAllocErrorRAM    db "Erreur: impossible d'allouer la RAM simulee.",10,0
msgAllocErrorVM     db "Erreur: impossible d'allouer la memoire virtuelle.",10,0
msgAllocOK          db "Allocation memoire reussie (RAM et memoire virtuelle).",10,0
msgMemHeaderInit    db 10,"Etat de la memoire ",10,0
fmtRamRange         db "RAM : [%p - %p]",10,0
fmtVmRange          db "VM  : [%p - %p]",10,10,0
msgSwappedFmt       db "Programme '%s' swappe en memoire virtuelle.",10,0
fmtSwapInfo         db "    VM : [%p - %p]",10,10,0

.code


; initialisatin de la memoire 

initMemory PROC
    sub rsp, 40

    ; Allocation RAM
    xor rcx, rcx
    mov rdx, RAM_SIZE
    mov r8d, 03000h                 ; MEM_RESERVE | MEM_COMMIT
    mov r9d, 04h                    ; PAGE_READWRITE
    call VirtualAlloc

    mov [ramBase], rax
    cmp rax, 0
    jne ALLOC_VM

    mov rcx, OFFSET msgAllocErrorRAM
    call printf
    jmp INIT_END

ALLOC_VM:
    ; Allocation VM
    xor rcx, rcx
    mov rdx, VM_SIZE
    mov r8d, 03000h
    mov r9d, 04h
    call VirtualAlloc

    mov [vmBase], rax
    cmp rax, 0
    jne ALLOC_OK

    mov rcx, OFFSET msgAllocErrorVM
    call printf
    jmp INIT_END

ALLOC_OK:
    mov rcx, OFFSET msgAllocOK
    call printf

    mov rcx, OFFSET msgMemHeaderInit
    call printf

    ; Affichage RAM
    mov rax, qword ptr [ramBase]
    mov rdx, rax
    mov r8,  qword ptr [RAM_SIZE]
    add r8,  rax
    dec r8
    mov rcx, OFFSET fmtRamRange
    call printf

    ; Affichage VM
    mov rax, qword ptr [vmBase]
    mov rdx, rax
    mov r8,  qword ptr [VM_SIZE]
    add r8,  rax
    dec r8
    mov rcx, OFFSET fmtVmRange
    call printf

INIT_END:
    add rsp, 40
    ret
initMemory ENDP


; swapOutOneProgram
; Cherche un programme RUNNING en haut de la RAM et le déplace en VM

swapOutOneProgram PROC
    sub rsp, 40
    xor ecx, ecx                  ; i = 0

SW_LOOP:
    mov eax, dword ptr [fileCount]
    cmp ecx, eax
    jge SW_NO_CANDIDATE

    ; Vérifier statut RUNNING
    mov eax, ecx
    imul eax, 4
    mov edx, dword ptr [progStatus + rax]
    cmp edx, STATUS_RUNNING
    jne SW_NEXT_I

    ; Vérifier adresse RAM valide
    mov eax, ecx
    imul eax, 8
    mov r8, qword ptr [progRamAddr + rax]
    cmp r8, 0
    je SW_NEXT_I

    ; Vérifier si c'est le bloc du haut
    mov eax, ecx
    imul eax, 8
    mov r9, qword ptr [progSizes + rax] ; taille

    mov r10, r8
    add r10, r9                         ; fin du bloc

    mov r11, qword ptr [ramBase]
    mov rax, qword ptr [ramUsed]
    add r11, rax                        ; sommet actuel RAM
    cmp r10, r11
    jne SW_NEXT_I

    ;vérification place VM
    mov rdx, qword ptr [vmUsed]
    mov rax, rdx
    add rax, r9
    mov r11, qword ptr [VM_SIZE]
    cmp rax, r11
    jg SW_NO_VM_SPACE

    ; Copie vers VM
    mov r10, qword ptr [vmBase]
    add r10, rdx                        ; r10 = destination VM

    mov rsi, r8                         ; Source (RAM)
    mov rdi, r10                        ; Dest (VM)
    mov rcx, r9                         ; Taille
    rep movsb

    ; Mise à jour variables
    mov qword ptr [vmUsed], rax         

    mov eax, dword ptr [fileCount]     
    
    
    
    mov eax, ecx
    imul eax, 8
    mov qword ptr [progVmAddr + rax], r10
    mov qword ptr [progRamAddr + rax], 0
    
    mov eax, ecx
    imul eax, 4
    mov dword ptr [progStatus + rax], STATUS_SWAPPED

    ; Réduire ramUsed
    mov rax, qword ptr [ramUsed]
    sub rax, r9
    mov qword ptr [ramUsed], rax

    ; Feedback utilisateur
    mov eax, ecx
    imul eax, MAX_NAME_LEN
    lea rdx, fileNames[rax]
    mov rcx, OFFSET msgSwappedFmt
    call printf

    mov rdx, r10
    mov r8, r10
    add r8, r9
    dec r8
    mov rcx, OFFSET fmtSwapInfo
    call printf

    mov eax, 1
    jmp SW_DONE

SW_NO_VM_SPACE:
    jmp SW_NO_CANDIDATE

SW_NEXT_I:
    inc ecx
    jmp SW_LOOP

SW_NO_CANDIDATE:
    mov eax, 0

SW_DONE:
    add rsp, 40
    ret
swapOutOneProgram ENDP


; reloadFromVM
; RCX = index du programme

reloadFromVM PROC
    sub rsp, 40
    mov ecx, ecx        ; index

    ; Récupérer taille
    mov eax, ecx
    imul eax, 8
    mov rdx, qword ptr [progSizes + rax]
    cmp rdx, 0
    je RF_FAIL

TRY_RF_ALLOC:
    ; Tenter allocation RAM
    mov rax, qword ptr [ramUsed]
    mov r8,  qword ptr [RAM_SIZE]
    mov r9,  rax            ; oldRamUsed
    add rax, rdx
    cmp rax, r8
    jg RF_NEED_SWAP

    ; Allocation OK
    mov qword ptr [ramUsed], rax
    mov r10, qword ptr [ramBase]
    add r10, r9              ; base dest RAM

    ; Source = VM
    mov eax, ecx
    imul eax, 8
    mov r11, qword ptr [progVmAddr + rax]

    ; Copie
    mov rsi, r11
    mov rdi, r10
    mov rcx, rdx ; count
    rep movsb

    ; Mise à jour Méta
    mov eax, ecx
    imul eax, 8
    mov qword ptr [progRamAddr + rax], r10
    mov qword ptr [progVmAddr  + rax], 0

    mov eax, ecx
    imul eax, 4
    mov dword ptr [progStatus + rax], STATUS_RUNNING

    mov eax, 1
    jmp RF_END

RF_NEED_SWAP:
    call swapOutOneProgram
    cmp eax, 0
    je RF_FAIL
    jmp TRY_RF_ALLOC

RF_FAIL:
    mov eax, 0

RF_END:
    add rsp, 40
    ret
reloadFromVM ENDP

END