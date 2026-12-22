import { TelegramIcon, WhatsAppIcon } from '~/components/messenger-icons'
import { telegramLink, whatsappLink } from '~/lib/order-message'
import type { SiteConfig } from '~/lib/types'

// The chat buttons of the owner, with a message that is already written.
export function ChatLinks({ config, message }: { config: SiteConfig; message: string }) {
  return (
    <div className="flex flex-col gap-3">
      <a
        href={whatsappLink(message, config.ownerWhatsapp)}
        target="_blank"
        rel="noopener noreferrer"
        className="flex h-14 items-center justify-center gap-2 rounded-full bg-[#1f8f4e] font-medium text-white"
      >
        <WhatsAppIcon />
        Написать в WhatsApp
      </a>
      <a
        href={telegramLink(message, config.ownerTelegram, config.siteUrl)}
        target="_blank"
        rel="noopener noreferrer"
        className="flex h-14 items-center justify-center gap-2 rounded-full bg-[#1f7fb8] font-medium text-white"
      >
        <TelegramIcon />
        Написать в Telegram
      </a>
    </div>
  )
}
