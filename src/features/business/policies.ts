export const informationRoutes = {
  'about-us': 'about',
  'contact-us': 'contact',
  'privacy-policy': 'privacy',
  'terms-and-conditions': 'terms',
  'shipping-policy': 'shipping',
  'return-refund-policy': 'returns',
  'cancellation-policy': 'cancellation',
  'exchange-policy': 'exchange-policy',
  'customisation-policy': 'customisation-policy',
  'grievance-redressal': 'grievance-redressal',
  'vendor-terms': 'vendor-terms',
  'intellectual-property-policy': 'intellectual-property-policy',
  'cookie-policy': 'cookie-policy',
  'legal-information': 'legal-information',
  'faqs': 'faqs',
  'saree-care': 'saree-care',
  'size-guide': 'size-guide',
} as const

export type InformationPath = keyof typeof informationRoutes
export type PageContent = { title: string; intro: string; sections: Array<[string, string]> }

export const policies: Partial<Record<InformationPath, PageContent>> = {
  'privacy-policy': {
    title: 'Privacy Policy', intro: 'How we handle personal information when you shop or contact us.',
    sections: [
      ['Information we collect', 'We collect account, contact, delivery and order details, shopping preferences, messages and information you choose to provide. Custom Studio can collect measurements and reference photographs. Complaint evidence is stored privately for authorised staff.'],
      ['How we use and share information', 'We use this information to operate your account, process orders and payments, arrange delivery, resolve requests and prevent misuse. Hosting, authentication, payment, delivery and communications providers may receive details needed for their services.'],
      ['Marketing choices', 'Marketing subscriptions are optional. You may withdraw consent or request removal through the contact page. Service messages about orders and complaints are handled separately.'],
      ['Retention and your requests', 'We retain information for the purpose for which it was collected and for obligations such as tax records and dispute handling. Contact us to request access, correction or deletion, or to raise a privacy concern. We may verify your identity and retain information where Indian law requires it.'],
    ],
  },
  'terms-and-conditions': {
    title: 'Terms & Conditions', intro: 'The terms for browsing and ordering on Factory1800.',
    sections: [
      ['Accounts and orders', 'Provide accurate contact and delivery information and keep your account credentials secure. Review your items, measurements where applicable, delivery details and total before placing an order.'],
      ['Product information', 'Product listings describe the item, material and variations where known. Colour and texture can appear differently across displays. Contact us when the delivered product differs materially from its description.'],
      ['Prices and payments', 'Review the item price, applicable taxes, delivery charges, discounts and total displayed during checkout. Use the payment options offered for your order. Payment providers process online payments where available.'],
      ['Delivery and after-sales', 'See the shipping, cancellation, return and exchange policies. Individual Custom Studio projects may have additional terms shown before approval.'],
      ['Applicable law', 'Indian law applies. These terms preserve remedies available to consumers under applicable law, including remedies for defective, damaged, incorrect or misrepresented goods.'],
    ],
  },
  'shipping-policy': {
    title: 'Shipping Policy', intro: 'Delivery options and fulfilment information.',
    sections: [['Delivery options', 'Available delivery options, estimates and charges are shown at checkout where available. Use a complete address and PIN code. Contact customer support about a failed delivery, delay or missing parcel.']],
  },
  'return-refund-policy': {
    title: 'Return & Refund Policy', intro: 'How to request help with a return or refund.',
    sections: [['Making a request', 'Contact us with the order reference, item and reason. Keep any packaging or images that help document the issue. Ask for return instructions before sending an item.'],
      ['Consumer remedies', 'You may seek applicable remedies for a defective, damaged, incorrect or misrepresented item. We will communicate the handling and refund method for an accepted request.']],
  },
  'cancellation-policy': {
    title: 'Cancellation Policy', intro: 'How to request cancellation of an order.',
    sections: [['Cancellation requests', 'Contact us with the order reference promptly. We will explain the options based on fulfilment status, any Custom Studio terms accepted for that order and applicable consumer rights.']],
  },
  'exchange-policy': {
    title: 'Exchange Policy', intro: 'How to request an exchange.',
    sections: [['Exchange requests', 'Contact us with the item, order reference and reason. Replacement availability depends on the item. Applicable remedies for defective, damaged, incorrect or misrepresented items remain available.']],
  },
  'customisation-policy': {
    title: 'Customisation Policy', intro: 'How Custom Studio requests and approvals work.',
    sections: [['Specifications and approval', 'Review the agreed design, measurements, quote and payment terms before approving a request. Ask about changes before work starts.'],
      ['Measurements and photographs', 'Share only reference photographs you are authorised to submit. We use measurements and references to assess and fulfil your request and to resolve related concerns.'],
      ['Issues with a finished product', 'Contact us if the item is defective, damaged, incorrect, misrepresented or differs from the agreed specification. Customisation terms preserve applicable consumer remedies.']],
  },
  'grievance-redressal': {
    title: 'Grievance Redressal', intro: 'Submit a complaint and keep a copy of your recorded submission.',
    sections: [['Response deadlines', 'The grievance officer will acknowledge receipt within 48 hours and redress the complaint within one month of receipt. Keep your complaint reference for follow-up. You may also use the National Consumer Helpline or other statutory remedies.']],
  },
  'vendor-terms': {
    title: 'Vendor Terms', intro: 'Responsibilities for independent sellers using the platform.',
    sections: [['Seller information', 'Provide accurate legal and tax information and keep your contact and business details current. Identify the actual seller and provide required origin, importer, stock, pricing and product information for each listing where applicable.'],
      ['Fulfilment and customer remedies', 'Meet agreed fulfilment terms, cooperate with grievance resolution, and honour applicable return, refund and exchange obligations. Use customer information only for authorised purposes.'],
      ['Rights and compliance', 'List only goods and materials you are authorised to sell or publish. Comply with applicable Indian consumer, tax, product disclosure and intellectual property requirements.']],
  },
  'intellectual-property-policy': {
    title: 'Intellectual Property Policy', intro: 'Rights in the materials displayed or submitted on the storefront.',
    sections: [['Storefront materials', 'Brand marks, editorial content, photos and designs belong to their respective rights holders. Obtain permission before reuse where it is required.'],
      ['Reporting a concern', 'Use the contact page to identify the work, affected listing, your relationship to the rights holder and a way to reach you.']],
  },
  'cookie-policy': {
    title: 'Cookie Policy', intro: 'How the site uses cookies and similar browser storage.',
    sections: [['Session and shopping storage', 'The site uses browser storage to support sign-in, shopping selections and storefront preferences. Browser controls can clear stored data and may sign you out or remove your bag.'],
      ['Optional marketing', 'Signing up for marketing communications is a separate choice. For information about personal data, see the Privacy Policy.']],
  },
  'legal-information': { title: 'Legal Information', intro: 'Corporate details and storefront policies.', sections: [] },
}

export const policyDecisions = [
  'Confirm delivery coverage, estimates, fees and return shipping responsibility.',
  'Confirm return, exchange, cancellation and refund conditions and processing times.',
  'Confirm warranty disclosures and Custom Studio payment and cancellation terms.',
  'Confirm actual processors, browser tracking, retention and deletion procedures.',
  'Review vendor terms, seller disclosures and ranking explanations where applicable.',
]
