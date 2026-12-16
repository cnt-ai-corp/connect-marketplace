require 'erb'

module ConnectMarket
  # The page a person sees when they open the buyer MCP address in a browser.
  # Plain Russian, no jargon: what the agent can do, how to connect, how to
  # disconnect. The longer guide lives in docs/mcp/buyers.ru.md.
  module BuyerMcpPage
    def self.render(origin)
      url = ERB::Util.html_escape("#{origin}/api/v3/store/mcp")
      mark = ERB::Util.html_escape("#{origin}/api/v3/brand/connect-market-mark.svg")

      <<~HTML
        <!doctype html>
        <html lang="ru"><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>AI-агент для покупок — Connect Market</title>
        <link rel="icon" href="#{mark}">
        <style>
          body{margin:0;font:16px/1.55 system-ui,-apple-system,"Segoe UI",Roboto,sans-serif;color:#111;background:#fff}
          main{max-width:640px;margin:0 auto;padding:32px 20px 64px}
          img{width:48px;height:48px;border-radius:10px}
          h1{font-size:26px;margin:16px 0 8px} h2{font-size:18px;margin:28px 0 8px}
          code{background:#f2f2f2;padding:2px 6px;border-radius:4px;word-break:break-all}
          li{margin:4px 0} p{margin:8px 0}
          @media (prefers-color-scheme:dark){body{background:#111;color:#eee}code{background:#222}}
        </style></head><body><main>
        <img src="#{mark}" alt="Connect Market">
        <h1>AI-агент для покупок</h1>
        <p>Агент ищет товары, собирает корзину, выбирает доставку и показывает ваши заказы. Оплату он не делает: вы платите сами по ссылке.</p>
        <h2>Адрес сервера</h2>
        <p><code>#{url}</code></p>
        <h2>Как подключить</h2>
        <ol>
          <li>Откройте в своём приложении с агентом раздел подключения серверов (в ConnectWorker: «Приложения»).</li>
          <li>Добавьте сервер по адресу выше.</li>
          <li>Войдите через Connect ID и подтвердите доступ. Почта для входа не нужна.</li>
        </ol>
        <h2>Что агент может и чего не может</h2>
        <ul>
          <li>Может: искать товары, менять корзину, выбирать адрес и доставку, смотреть заказы.</li>
          <li>Не может: платить, менять профиль, удалять аккаунт, видеть чужие данные.</li>
        </ul>
        <h2>Как отключить</h2>
        <p>В Connect Market откройте «Аккаунт → Агенты» и отключите приложение. Доступ закроется сразу.</p>
        <h2>Если не получается</h2>
        <ul>
          <li>«Сервис не позволил зарегистрироваться»: напишите нам, укажите приложение и время.</li>
          <li>Агент не видит корзину: войдите заново и подтвердите доступ ещё раз.</li>
        </ul>
        </main></body></html>
      HTML
    end
  end
end
