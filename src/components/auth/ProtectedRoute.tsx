import { Navigate, Outlet, useLocation } from 'react-router-dom'
import { useAuth } from '../../context/AuthContext'
export function ProtectedRoute(){const {user,loading}=useAuth();const location=useLocation();if(loading)return <div className="page-loader" role="status"><span/><span/><span/><p>Checking your session…</p></div>;return user?<Outlet/>:<Navigate to="/login" replace state={{from:location.pathname}}/>}
