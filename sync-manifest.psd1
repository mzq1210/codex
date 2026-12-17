@{
    # Explicit allow-list. Export and install scripts do not touch files outside it.
    AllowedSkills = @(
        'brain-capture'
        'brain-distill'
        'brain-help'
        'brain-review'
        'brain-search'
        'brain-sync'
        'database-design'
    )

    ManagedInstruction = 'instructions/AGENTS.md'
}
