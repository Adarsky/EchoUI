import Foundation

extension ChatMathTypesetter {
    static let spacing: [String: CGFloat] = ["\\,": 0.16, "\\:": 0.22, "\\;": 0.28, "\\!": -0.12, "\\ ": 0.33, "~": 0.33,
                                              "\\quad": 1, "\\qquad": 2]
    static let functions: Set<String> = Set("sin cos tan cot sec csc arcsin arccos arctan sinh cosh tanh ln lg log lim inf sup exp min max det gcd dim arg mod".split(separator: " ").map { "\\" + $0 })
    static let limits: Set<String> = ["\\sum", "\\prod", "\\bigcup", "\\bigcap", "\\lim", "\\max", "\\min", "\\inf", "\\sup"]
    static let largeOperators: Set<String> = ["\\sum", "\\prod", "\\bigcup", "\\bigcap", "\\int", "\\iint", "\\iiint", "\\oint"]
    static let operators = Set("=+−±∓×÷⋅⋆≤≥≈≠≡∝∈∉∩∪⊂⊃⊆⊇→←↔⇒⇔<>∼≃≅∧∨⊕⊗".map(String.init))
    static let blackboard = ["R": "ℝ", "Q": "ℚ", "N": "ℕ", "Z": "ℤ", "C": "ℂ", "P": "ℙ", "H": "ℍ"]
    static let matrices = ["matrix": ("", ""), "pmatrix": ("(", ")"), "bmatrix": ("[", "]"), "Bmatrix": ("{", "}"),
                           "vmatrix": ("|", "|"), "Vmatrix": ("‖", "‖"), "cases": ("{", ""), "aligned": ("", ""),
                           "align": ("", ""), "align*": ("", ""), "gathered": ("", ""),
                           "equation": ("", ""), "equation*": ("", "")]
    static let symbols: [String: String] = [
        "-": "−", "\\alpha": "α", "\\beta": "β", "\\gamma": "γ", "\\delta": "δ", "\\epsilon": "ϵ", "\\varepsilon": "ε",
        "\\zeta": "ζ", "\\eta": "η", "\\theta": "θ", "\\vartheta": "ϑ", "\\iota": "ι", "\\kappa": "κ", "\\lambda": "λ",
        "\\mu": "μ", "\\nu": "ν", "\\xi": "ξ", "\\pi": "π", "\\rho": "ρ", "\\sigma": "σ", "\\tau": "τ", "\\upsilon": "υ",
        "\\phi": "ϕ", "\\varphi": "φ", "\\chi": "χ", "\\psi": "ψ", "\\omega": "ω", "\\Gamma": "Γ", "\\Delta": "Δ",
        "\\Theta": "Θ", "\\Lambda": "Λ", "\\Xi": "Ξ", "\\Pi": "Π", "\\Sigma": "Σ", "\\Upsilon": "Υ", "\\Phi": "Φ",
        "\\Psi": "Ψ", "\\Omega": "Ω", "\\infty": "∞", "\\partial": "∂", "\\nabla": "∇", "\\ell": "ℓ", "\\hbar": "ℏ",
        "\\int": "∫", "\\iint": "∬", "\\iiint": "∭", "\\oint": "∮", "\\sum": "∑", "\\prod": "∏",
        "\\cdot": "⋅", "\\times": "×", "\\div": "÷", "\\pm": "±", "\\mp": "∓", "\\ast": "∗", "\\circ": "∘",
        "\\le": "≤", "\\ge": "≥", "\\leq": "≤", "\\geq": "≥", "\\lt": "<", "\\gt": ">", "\\neq": "≠", "\\ne": "≠",
        "\\sim": "∼", "\\approx": "≈", "\\equiv": "≡", "\\simeq": "≃", "\\cong": "≅", "\\propto": "∝", "\\perp": "⊥",
        "\\in": "∈", "\\notin": "∉", "\\subset": "⊂", "\\supset": "⊃", "\\subseteq": "⊆", "\\supseteq": "⊇",
        "\\forall": "∀", "\\exists": "∃", "\\emptyset": "∅", "\\varnothing": "∅", "\\neg": "¬", "\\cup": "∪",
        "\\cap": "∩", "\\bigcup": "⋃", "\\bigcap": "⋂", "\\land": "∧", "\\lor": "∨", "\\oplus": "⊕", "\\otimes": "⊗",
        "\\to": "→", "\\rightarrow": "→", "\\leftarrow": "←", "\\leftrightarrow": "↔", "\\mapsto": "↦",
        "\\Rightarrow": "⇒", "\\implies": "⇒", "\\Leftrightarrow": "⇔", "\\iff": "⇔", "\\prime": "′", "'": "′",
        "\\dots": "…", "\\cdots": "⋯", "\\ldots": "…", "\\vdots": "⋮", "\\ddots": "⋱", "\\degree": "°",
        "\\{": "{", "\\}": "}", "\\lbrace": "{", "\\rbrace": "}", "\\langle": "⟨", "\\rangle": "⟩",
        "\\lfloor": "⌊", "\\rfloor": "⌋", "\\lceil": "⌈", "\\rceil": "⌉", "\\vert": "|", "\\lvert": "|",
        "\\rvert": "|", "\\|": "‖", "\\Vert": "‖", "\\lVert": "‖", "\\rVert": "‖",
        "\\%": "%", "\\$": "$", "\\&": "&", "\\#": "#", "\\_": "_"
    ]
}
