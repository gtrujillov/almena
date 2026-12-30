import CodeFacts
import Foundation
import Testing
@testable import Almena

private final class Here {}
private let helper = IndexHelper(program: Bundle(for: Here.self).bundleURL.deletingLastPathComponent().appendingPathComponent("almena-indexer"))

private func facts(_ texts: [String: String]) async throws -> [FileFacts] {
    try await helper.read(texts.keys.sorted(), in: FileManager.default.temporaryDirectory, texts: texts)
}

/// The same thing happens in every language: a payment charged the sum, and now it charges the total with its coupon.
struct Story: CustomTestStringConvertible, Sendable {
    let name: String
    /// Where the change is, and what it said before and after.
    let file: String, old: String, new: String
    /// How the drawing calls each thing.
    let pay: String, gone: String, came: String, start: String
    var also: [String] = []
    let files: [String: String]
    var testDescription: String { name }
    var fixed: [String: String] { files.merging([file: files[file]!.replacingOccurrences(of: old, with: new)]) { $1 } }
}

let stories: [Story] = [
    Story(name: "TypeScript, an API", file: "src/services/checkout.service.ts", old: "cart.sum()", new: "cart.total()", pay: "CheckoutService.pay()", gone: "Cart.sum()", came: "Cart.total()", start: "checkout.routes.ts", also: ["CheckoutController.pay()", "PaymentGateway.charge()"], files: [
        "src/routes/checkout.routes.ts": "import { Router } from \"express\";\nimport { CheckoutController } from \"../controllers/checkout.controller\";\n\nconst router = Router();\nconst controller = new CheckoutController();\n\nrouter.post(\"/checkout\", (req, res) => controller.pay(req, res));\n\nexport default router;\n",
        "src/controllers/checkout.controller.ts": "import { Request, Response } from \"express\";\nimport { CheckoutService } from \"../services/checkout.service\";\n\nexport class CheckoutController {\n  constructor(private readonly service: CheckoutService) {}\n\n  async pay(req: Request, res: Response): Promise<void> {\n    const receipt = await this.service.pay(req.body.cart);\n    res.json(receipt);\n  }\n}\n",
        "src/services/checkout.service.ts": "import { Cart } from \"../models/cart\";\nimport { PaymentGateway } from \"../gateways/payment.gateway\";\n\nexport class CheckoutService {\n  constructor(private gateway: PaymentGateway) {}\n\n  async pay(cart: Cart): Promise<Receipt> {\n    return this.gateway.charge(cart.sum());\n  }\n}\n",
        "src/gateways/payment.gateway.ts": "export class PaymentGateway {\n  async charge(amount: number) {\n    return fetch(\"/charge\", { method: \"POST\", body: String(amount) });\n  }\n}\n",
        "src/models/cart.ts": "export class Cart {\n  sum(): number {\n    return 100;\n  }\n\n  total(): number {\n    return this.sum() - 10;\n  }\n}\n"
    ]),
    Story(name: "React", file: "src/hooks/useCheckout.ts", old: "sum(cart)", new: "total(cart)", pay: "useCheckout()", gone: "sum()", came: "total()", start: "PayButton", also: ["PayButton()", "charge()"], files: [
        "src/pages/CheckoutPage.tsx": "import { PayButton } from \"../components/PayButton\";\n\nexport default function CheckoutPage() {\n  return (\n    <main>\n      <PayButton label=\"Pay\" />\n    </main>\n  );\n}\n",
        "src/components/PayButton.tsx": "import { memo } from \"react\";\nimport { useCheckout } from \"../hooks/useCheckout\";\n\nexport const PayButton = memo(({ label }: { label: string }) => {\n  const { pay } = useCheckout();\n  return <button onClick={pay}>{label}</button>;\n});\n",
        "src/hooks/useCheckout.ts": "import { useCallback } from \"react\";\nimport { charge } from \"@/api/payments\";\nimport { sum, total } from \"@/lib/cart\";\n\nexport const useCheckout = () => {\n  const pay = useCallback(async (cart: Cart) => {\n    await charge(sum(cart));\n  }, []);\n  return { pay };\n};\n",
        "src/api/payments.ts": "export async function charge(amount: number) {\n  return fetch(`/api/pay?amount=${amount}`);\n}\n",
        "src/lib/cart.ts": "export const sum = (cart: Cart) => cart.items.reduce((all, one) => all + one.price, 0);\nexport const total = (cart: Cart) => sum(cart) - 10;\n"
    ]),
    Story(name: "JavaScript with require", file: "lib/checkout.js", old: "sum(cart)", new: "total(cart)", pay: "pay()", gone: "sum()", came: "total()", start: "server.js", files: [
        "server.js": "const express = require('express');\nconst checkout = require('./lib/checkout');\n\nconst app = express();\napp.post('/pay', checkout.pay);\napp.listen(3000);\n",
        "lib/checkout.js": "const { sum, total } = require('./cart');\n\nasync function pay(req, res) {\n  const cart = req.body;\n  res.json({ paid: sum(cart) });\n}\n\nmodule.exports = { pay };\n",
        "lib/cart.js": "function sum(cart) {\n  return cart.length;\n}\n\nfunction total(cart) {\n  return sum(cart) - 10;\n}\n\nmodule.exports = { sum, total };\n"
    ]),
    Story(name: "Python", file: "shop/services/checkout.py", old: "cart.sum()", new: "cart.total()", pay: "CheckoutService.pay()", gone: "Cart.sum()", came: "Cart.total()", start: "create_order", also: ["PaymentClient.charge()"], files: [
        "shop/api/orders.py": "from fastapi import APIRouter\n\nfrom shop.services.checkout import CheckoutService\n\nrouter = APIRouter()\n\n\n@router.post(\"/orders\")\nasync def create_order(body: dict):\n    service = CheckoutService()\n    return await service.pay(body[\"cart\"])\n",
        "shop/services/checkout.py": "from ..clients.payment import PaymentClient\nfrom ..models.cart import Cart\n\n\nclass CheckoutService:\n    def __init__(self) -> None:\n        self.client = PaymentClient()\n\n    async def pay(self, cart: Cart) -> str:\n        return await self.client.charge(cart.sum())\n",
        "shop/clients/payment.py": "class PaymentClient:\n    async def charge(self, amount: int) -> str:\n        return str(amount)\n",
        "shop/models/cart.py": "class Cart:\n    def sum(self) -> int:\n        return 100\n\n    def total(self) -> int:\n        return self.sum() - 10\n"
    ]),
    Story(name: "Java", file: "src/main/java/shop/CheckoutService.java", old: "cart.sum()", new: "cart.total()", pay: "CheckoutService.pay()", gone: "Cart.sum()", came: "Cart.total()", start: "CheckoutController.pay", also: ["PaymentGateway.charge()", "BankGateway.charge()"], files: [
        "src/main/java/shop/CheckoutController.java": "package shop;\n\n@RestController\npublic class CheckoutController {\n    private final CheckoutService service;\n\n    public CheckoutController(CheckoutService service) {\n        this.service = service;\n    }\n\n    @PostMapping(\"/checkout\")\n    public Receipt pay(@RequestBody Cart cart) {\n        return service.pay(cart);\n    }\n}\n",
        "src/main/java/shop/CheckoutService.java": "package shop;\n\n@Service\npublic class CheckoutService {\n    @Autowired\n    private PaymentGateway gateway;\n\n    public Receipt pay(Cart cart) {\n        return gateway.charge(cart.sum());\n    }\n}\n",
        "src/main/java/shop/PaymentGateway.java": "package shop;\n\npublic interface PaymentGateway {\n    Receipt charge(int amount);\n}\n",
        "src/main/java/shop/BankGateway.java": "package shop;\n\npublic class BankGateway implements PaymentGateway {\n    @Override\n    public Receipt charge(int amount) {\n        return new Receipt(amount);\n    }\n}\n",
        "src/main/java/shop/Cart.java": "package shop;\n\npublic class Cart {\n    public int sum() {\n        return 100;\n    }\n\n    public int total() {\n        return sum() - 10;\n    }\n}\n"
    ]),
    Story(name: "Kotlin", file: "app/CheckoutViewModel.kt", old: "cart.sum()", new: "cart.total()", pay: "CheckoutViewModel.pay()", gone: "Cart.sum()", came: "Cart.total()", start: "CheckoutScreen", also: ["PaymentRepository.charge()"], files: [
        "app/CheckoutScreen.kt": "package app\n\n@Composable\nfun CheckoutScreen(viewModel: CheckoutViewModel) {\n    Button(onClick = { viewModel.pay() }) {\n        Text(\"Pay\")\n    }\n}\n",
        "app/CheckoutViewModel.kt": "package app\n\nclass CheckoutViewModel(private val payments: PaymentRepository) : ViewModel() {\n    private val cart = Cart()\n\n    fun pay() {\n        viewModelScope.launch {\n            payments.charge(cart.sum())\n        }\n    }\n}\n",
        "app/PaymentRepository.kt": "package app\n\nclass PaymentRepository {\n    suspend fun charge(amount: Int) {\n        println(amount)\n    }\n}\n",
        "app/Cart.kt": "package app\n\ndata class Cart(val prices: List<Int> = listOf()) {\n    fun sum(): Int = prices.sum()\n\n    fun total(): Int = sum() - 10\n}\n"
    ]),
    Story(name: "Go", file: "internal/checkout/service.go", old: "c.Sum()", new: "c.Total()", pay: "Service.Pay()", gone: "Cart.Sum()", came: "Cart.Total()", start: "main", also: ["Handler.Pay()", "Charger.Charge()", "Bank.Charge()"], files: [
        "cmd/server/main.go": "package main\n\nimport (\n\t\"net/http\"\n\n\t\"example.com/shop/internal/api\"\n)\n\nfunc main() {\n\th := api.NewHandler()\n\thttp.HandleFunc(\"/pay\", h.Pay)\n}\n",
        "internal/api/handler.go": "package api\n\nimport \"example.com/shop/internal/checkout\"\n\ntype Handler struct {\n\tservice *checkout.Service\n}\n\nfunc NewHandler() *Handler {\n\treturn &Handler{service: checkout.NewService()}\n}\n\nfunc (h *Handler) Pay(w http.ResponseWriter, r *http.Request) {\n\tif err := h.service.Pay(r.Context()); err != nil {\n\t\treturn\n\t}\n}\n",
        "internal/checkout/service.go": "package checkout\n\nimport (\n\t\"context\"\n\n\t\"example.com/shop/internal/cart\"\n)\n\ntype Charger interface {\n\tCharge(amount int) error\n}\n\ntype Service struct {\n\tcharger Charger\n}\n\nfunc NewService() *Service {\n\treturn &Service{}\n}\n\nfunc (s *Service) Pay(ctx context.Context) error {\n\tc := cart.New()\n\treturn s.charger.Charge(c.Sum())\n}\n",
        "internal/bank/bank.go": "package bank\n\ntype Bank struct{}\n\nfunc (b Bank) Charge(amount int) error {\n\treturn nil\n}\n",
        "internal/cart/cart.go": "package cart\n\ntype Cart struct {\n\tprices []int\n}\n\nfunc New() *Cart {\n\treturn &Cart{}\n}\n\nfunc (c *Cart) Sum() int {\n\treturn 100\n}\n\nfunc (c *Cart) Total() int {\n\treturn c.Sum() - 10\n}\n"
    ]),
    Story(name: "Rust", file: "src/checkout.rs", old: "self.cart.sum()", new: "self.cart.total()", pay: "Checkout.pay()", gone: "Cart.sum()", came: "Cart.total()", start: "main", also: ["charge()"], files: [
        "src/main.rs": "mod cart;\nmod checkout;\nmod gateway;\n\nuse crate::cart::Cart;\nuse crate::checkout::Checkout;\n\nfn main() {\n    let checkout = Checkout::new(Cart::default());\n    checkout.pay().unwrap();\n}\n",
        "src/checkout.rs": "use crate::cart::Cart;\nuse crate::gateway;\n\npub struct Checkout {\n    cart: Cart,\n}\n\nimpl Checkout {\n    pub fn new(cart: Cart) -> Self {\n        Self { cart }\n    }\n\n    pub fn pay(&self) -> Result<(), String> {\n        gateway::charge(self.cart.sum())\n    }\n}\n",
        "src/gateway.rs": "pub fn charge(amount: i32) -> Result<(), String> {\n    println!(\"{}\", amount);\n    Ok(())\n}\n",
        "src/cart.rs": "#[derive(Default)]\npub struct Cart {\n    prices: Vec<i32>,\n}\n\nimpl Cart {\n    pub fn sum(&self) -> i32 {\n        100\n    }\n\n    pub fn total(&self) -> i32 {\n        self.sum() - 10\n    }\n}\n"
    ]),
    Story(name: "Ruby", file: "app/services/checkout_service.rb", old: "@cart.sum", new: "@cart.total", pay: "CheckoutService.pay()", gone: "Cart.sum()", came: "Cart.total()", start: "CheckoutsController.create", also: ["PaymentGateway.charge()"], files: [
        "app/controllers/checkouts_controller.rb": "class CheckoutsController < ApplicationController\n  def create\n    service = CheckoutService.new\n    service.pay\n    redirect_to root_path\n  end\nend\n",
        "app/services/checkout_service.rb": "class CheckoutService\n  def initialize\n    @cart = Cart.new\n  end\n\n  def pay\n    PaymentGateway.charge(@cart.sum)\n  end\nend\n",
        "app/gateways/payment_gateway.rb": "class PaymentGateway\n  def self.charge(amount)\n    puts amount\n  end\nend\n",
        "app/models/cart.rb": "class Cart < ApplicationRecord\n  def sum\n    100\n  end\n\n  def total\n    sum - 10\n  end\nend\n"
    ]),
    Story(name: "C#", file: "Shop/Services/CheckoutService.cs", old: "cart.Sum()", new: "cart.Total()", pay: "CheckoutService.Pay()", gone: "Cart.Sum()", came: "Cart.Total()", start: "CheckoutController.Pay", also: ["IPaymentGateway.Charge()", "BankGateway.Charge()"], files: [
        "Shop/Controllers/CheckoutController.cs": "namespace Shop.Controllers;\n\n[ApiController]\npublic class CheckoutController : ControllerBase\n{\n    private readonly CheckoutService _service;\n\n    public CheckoutController(CheckoutService service)\n    {\n        _service = service;\n    }\n\n    [HttpPost]\n    public async Task<IActionResult> Pay(Cart cart)\n    {\n        return Ok(await _service.Pay(cart));\n    }\n}\n",
        "Shop/Services/CheckoutService.cs": "namespace Shop.Services;\n\npublic class CheckoutService(IPaymentGateway gateway)\n{\n    public async Task<Receipt> Pay(Cart cart)\n    {\n        return await gateway.Charge(cart.Sum());\n    }\n}\n",
        "Shop/Gateways/IPaymentGateway.cs": "namespace Shop.Gateways;\n\npublic interface IPaymentGateway\n{\n    Task<Receipt> Charge(int amount);\n}\n",
        "Shop/Gateways/BankGateway.cs": "namespace Shop.Gateways;\n\npublic class BankGateway : IPaymentGateway\n{\n    public Task<Receipt> Charge(int amount) => Task.FromResult(new Receipt(amount));\n}\n",
        "Shop/Models/Cart.cs": "namespace Shop.Models;\n\npublic class Cart\n{\n    public int Sum() => 100;\n\n    public int Total()\n    {\n        return Sum() - 10;\n    }\n}\n"
    ]),
    Story(name: "PHP", file: "app/Services/CheckoutService.php", old: "$cart->sum()", new: "$cart->total()", pay: "CheckoutService.pay()", gone: "Cart.sum()", came: "Cart.total()", start: "web.php", also: ["CheckoutController.store()", "PaymentGateway.charge()"], files: [
        "routes/web.php": "<?php\n\nuse App\\Http\\Controllers\\CheckoutController;\n\nRoute::post('/checkout', [CheckoutController::class, 'store']);\n",
        "app/Http/Controllers/CheckoutController.php": "<?php\n\nnamespace App\\Http\\Controllers;\n\nclass CheckoutController extends Controller\n{\n    public function __construct(private CheckoutService $service)\n    {\n    }\n\n    public function store(Request $request)\n    {\n        return $this->service->pay(new Cart());\n    }\n}\n",
        "app/Services/CheckoutService.php": "<?php\n\nnamespace App\\Services;\n\nclass CheckoutService\n{\n    private PaymentGateway $gateway;\n\n    public function pay(Cart $cart): string\n    {\n        return $this->gateway->charge($cart->sum());\n    }\n}\n",
        "app/Services/PaymentGateway.php": "<?php\n\nnamespace App\\Services;\n\nclass PaymentGateway\n{\n    public function charge(int $amount): string\n    {\n        return (string) $amount;\n    }\n}\n",
        "app/Models/Cart.php": "<?php\n\nnamespace App\\Models;\n\nclass Cart extends Model\n{\n    public function sum(): int\n    {\n        return 100;\n    }\n\n    public function total(): int\n    {\n        return $this->sum() - 10;\n    }\n}\n"
    ]),
    Story(name: "C++", file: "src/checkout.cpp", old: "cart_.sum()", new: "cart_.total()", pay: "Checkout.pay()", gone: "Cart.sum()", came: "Cart.total()", start: "main", also: ["Gateway.charge()"], files: [
        "src/main.cpp": "#include \"checkout.h\"\n\nint main() {\n    shop::Checkout checkout;\n    return checkout.pay();\n}\n",
        "src/checkout.h": "#pragma once\n#include <memory>\n#include \"cart.h\"\n#include \"gateway.h\"\n\nnamespace shop {\nclass Checkout {\npublic:\n    int pay();\n\nprivate:\n    Cart cart_;\n    std::unique_ptr<Gateway> gateway_;\n};\n}\n",
        "src/checkout.cpp": "#include \"checkout.h\"\n\nnamespace shop {\nint Checkout::pay() {\n    return gateway_->charge(cart_.sum());\n}\n}\n",
        "src/gateway.h": "#pragma once\n\nclass Gateway {\npublic:\n    int charge(int amount) { return amount; }\n};\n",
        "src/cart.h": "#pragma once\n\nclass Cart {\npublic:\n    int sum() const;\n    int total() const;\n};\n",
        "src/cart.cpp": "#include \"cart.h\"\n\nint Cart::sum() const { return 100; }\n\nint Cart::total() const { return sum() - 10; }\n"
    ]),
    Story(name: "C", file: "src/checkout.c", old: "cart_sum(cart)", new: "cart_total(cart)", pay: "checkout_pay()", gone: "cart_sum()", came: "cart_total()", start: "main", files: [
        "src/main.c": "#include \"checkout.h\"\n\nint main(void) {\n    struct cart c = {0};\n    return checkout_pay(&c);\n}\n",
        "src/checkout.h": "#include \"cart.h\"\n\nint checkout_pay(const struct cart *cart);\n",
        "src/checkout.c": "#include \"checkout.h\"\n\nint checkout_pay(const struct cart *cart) {\n    return cart_sum(cart);\n}\n",
        "src/cart.h": "struct cart {\n    int items;\n};\n\nint cart_sum(const struct cart *cart);\nint cart_total(const struct cart *cart);\n",
        "src/cart.c": "#include \"cart.h\"\n\nint cart_sum(const struct cart *cart) {\n    return cart->items;\n}\n\nint cart_total(const struct cart *cart) {\n    return cart_sum(cart) - 10;\n}\n"
    ])
]

@Test(arguments: stories) func theFlowIsTheSameInEveryLanguage(_ story: Story) async throws {
    let old = try await facts(story.files), new = try await facts(story.fixed)
    #expect(old.filter(\.partial).map(\.path) == [])
    let chart = FlowChart(before: old, after: new, changed: [story.file])
    #expect(chart.flows.count == 1 && chart.others.isEmpty)
    let flow = try #require(chart.flows.first), drawn = "\(flow.nodes.map(\.title)) \(flow.edges.map(\.id))"
    let pay = try #require(flow.nodes.first { $0.title == story.pay }, "\(drawn)")
    #expect(flow.focus == pay.id && pay.role == .changed)
    #expect(flow.news(of: pay.id).gone == [story.gone] && flow.news(of: pay.id).new == [story.came], "\(drawn)")
    #expect(flow.reach == [story.start], "\(drawn)")
    for title in story.also { #expect(flow.nodes.contains { $0.title == title }, "\(title): \(drawn)") }
    // The code that is shown is the one of the function.
    let text = story.fixed[pay.path]!.components(separatedBy: "\n")
    #expect(text[(pay.line - 1)..<pay.end].contains { $0.contains(story.new) })
}

@Test(arguments: stories) func spacesAreNotAChangeInAnyLanguage(_ story: Story) async throws {
    let mark = story.file.hasSuffix(".py") || story.file.hasSuffix(".rb") ? "# note" : "// note"
    let tidy = story.files.merging([story.file: story.files[story.file]!.replacingOccurrences(of: "\n\n", with: "\n\n\n\(mark)\n")]) { $1 }
    #expect(tidy != story.files)
    #expect(FlowChart(before: try await facts(story.files), after: try await facts(tidy), changed: [story.file]).flows.isEmpty)
}

@Test func theSameNameInTwoFilesIsNotTheSameThing() async throws {
    let files = [
        "src/a/format.ts": "export function price() { return 1 }\n", "src/b/format.ts": "export function price() { return 2 }\n",
        "src/a/one.ts": "import { price } from './format';\nexport function one() { return price() }\n",
        "src/b/two.ts": "import { price as cost } from './format';\nexport function two() { return cost() }\n",
        "src/c/three.ts": "import { price } from 'some-library';\nexport function three() { return price() }\n",
        "ios/Price.swift": "func price() -> Int { 3 }\nfunc four() -> Int { price() }\n"
    ]
    let graph = CodeGraph(try await facts(files))
    #expect(graph.callees["src/a/one.ts:one()"] == ["src/a/format.ts:price()"])
    #expect(graph.callees["src/b/two.ts:two()"] == ["src/b/format.ts:price()"])
    #expect(graph.callees["src/c/three.ts:three()"] == nil)
    #expect(graph.callees["four()"] == ["price()"])
}

@Test func whatOldModulesGiveIsRead() async throws {
    let files = ["a.js": "exports.one = function () { return two(); };\nfunction two() {}\nmodule.exports = { three: () => two(), four() { return two(); } };\nfunction Cart() {}\nCart.prototype.total = function () { return two(); };\n"]
    #expect(Set(CodeGraph(try await facts(files)).callers["a.js:two()"] ?? []) == ["a.js:one()", "a.js:three()", "a.js:four()", "a.js:Cart.total()"])
}

@Test func aNameThatManyTypesShareDoesNotStopTheDrawing() async throws {
    var files: [String: String] = ["base.h": "struct base { void run(); };\n"]
    for number in 0..<60 { files["\(number).h"] = "struct one : two { void a() { help(); } };\nstruct two : one, base {};\n" }
    let all = try await facts(files), start = Date.now
    _ = CodeGraph(all)
    #expect(Date.now.timeIntervalSince(start) < 2)
}

@Test func aFileThatMovesIsNotNews() async throws {
    let before = ["old/cart.py": "def total():\n    return 1\n"], after = ["new/cart.py": "def total():\n    return 1\n"]
    #expect(FlowChart(before: try await facts(before), after: try await facts(after), changed: ["new/cart.py"], moved: ["old/cart.py": "new/cart.py"]).flows.isEmpty)
}

@Test func leavingABlockInPythonIsAChange() async throws {
    let one = ["a.py": "def f(x):\n    if x:\n        a()\n        b()\n"], two = ["a.py": "def f(x):\n    if x:\n        a()\n    b()\n"]
    #expect(FlowChart(before: try await facts(one), after: try await facts(two), changed: ["a.py"]).flows.count == 1)
}

/// Draws a commit of any project: ALMENA_REPO=<folder> ALMENA_FLOW=<commit> swift test --filter flowOfAnyProject
@Test(.enabled(if: ProcessInfo.processInfo.environment["ALMENA_REPO"] != nil)) func flowOfAnyProject() async throws {
    let values = ProcessInfo.processInfo.environment, git = Git(), root = URL(fileURLWithPath: values["ALMENA_REPO"]!), commit = values["ALMENA_FLOW"] ?? "HEAD"
    let start = Date.now
    let names = try await git.run(["ls-tree", "-r", "--name-only", commit], in: root, limit: 64_000_000).split(separator: "\n").map(String.init), files = names.filter(IndexOrder.reads)
    let now = try await helper.read(files, in: root), read = Date.now.timeIntervalSince(start)
    let changed = try await git.run(["diff", "--name-only", commit + "~1", commit], in: root).split(separator: "\n").map(String.init)
    var texts: [String: String] = [:], news: [String: String] = [:]
    for file in changed where IndexOrder.reads(file) {
        if let text = try? await git.run(["show", "\(commit)~1:\(file)"], in: root) { texts[file] = text }
        if let text = try? await git.run(["show", "\(commit):\(file)"], in: root) { news[file] = text }
    }
    let after = now.filter { !changed.contains($0.path) } + (try await helper.read(news.keys.sorted(), in: root, texts: news))
    let before = now.filter { !changed.contains($0.path) } + (try await helper.read(texts.keys.sorted(), in: root, texts: texts))
    let drawing = Date.now, graph = CodeGraph(now), architecture = Architecture(paths: Set(names), facts: now)
    let chart = FlowChart(before: before, after: after, changed: changed, architecture: architecture)
    print("REPO", root.lastPathComponent, files.count, "files", "read", read, "drawn", Date.now.timeIntervalSince(drawing), "partial", now.filter(\.partial).count, "functions", graph.places.count, "links", graph.links.count, "sure", graph.links.values.filter { $0 }.count)
    print("REPO partial", now.filter(\.partial).prefix(6).map(\.path))
    print("REPO layers", chart.layers.map { layer in (layer.pattern?.rawValue ?? "-") + ": " + layer.pieces.map { "\($0.seat.part.name) \($0.files.count)" }.joined(separator: ", ") }, "known", names.filter { architecture.place($0) != nil }.count, "of", names.filter(Architecture.reads).count, "unknown", chart.unknown.prefix(5))
    for flow in chart.flows.prefix(2) {
        print("REPO == hidden", flow.hidden, "reach", flow.reach)
        for node in flow.nodes { print("REPO   ", node.column, node.role, node.title, node.path, node.place?.label ?? "-") }
        for edge in flow.edges { print("REPO      ", edge.from.suffix(40), "→", edge.to.suffix(40), edge.state, edge.possible ? "?" : "") }
    }
}
