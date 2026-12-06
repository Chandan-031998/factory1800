/** @type {import('tailwindcss').Config} */
export default {
  content: ['./index.html', './src/**/*.{js,ts,jsx,tsx}'],
  theme: {
    extend: {
      colors: { burgundy: '#760F2B', gold: '#BFA36B', ivory: '#FCF8F2', beige: '#E8DCD0', charcoal: '#242020' },
      fontFamily: { display: ['Cormorant Garamond', 'serif'], sans: ['DM Sans', 'sans-serif'] }
    }
  },
  plugins: []
}
